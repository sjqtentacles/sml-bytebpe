(* Tests for sml-bytebpe.

   Tier 1 (core BPE algorithm) uses a tiny CUSTOM vocab/merges whose tokenization
   is hand-derivable, proving the merge algorithm + byte mapping independently of
   any GPT-2 file. Tier 2 (GPT-2 conformance) uses `Golden` -- a curated slice of
   the official GPT-2 vocab.json/merges.txt with token-id goldens from tiktoken
   (tools/gen_reference.py) -- and asserts exact real GPT-2 ids + `decode o encode
   = id`. All output is integers/strings, hence byte-identical across compilers. *)

structure Tests =
struct
  open Harness
  structure X = Bytebpe

  fun run () =
    let
      val () = section "byteToUnicode / unicodeToByte (GPT-2 bytes_to_unicode)"
      val () = checkIntList "byteToUnicode over 0..255 matches reference"
                 (Golden.byteCp, List.tabulate (256, X.byteToUnicode))
      val () = check "unicodeToByte inverts byteToUnicode over 0..255"
                 (List.all (fn b => X.unicodeToByte (X.byteToUnicode b) = b)
                           (List.tabulate (256, fn b => b)))

      val () = section "pretokenize (GPT-2 fixed split)"
      val () = checkStringList "hello world" (["hello", " world"], X.pretokenize "hello world")
      val () = checkStringList "a   b"        (["a", "  ", " b"],   X.pretokenize "a   b")
      (* only U+0020 joins the run after it: the pattern says ` ?`, not `\s?` *)
      val () = checkStringList "tab before a word" (["\t", "word"], X.pretokenize "\tword")
      val () = checkStringList "blank line" (["a", "\n", "\n", "b"], X.pretokenize "a\n\nb")
      val () = checkStringList "newline then space" (["a", "\n", " b"], X.pretokenize "a\n b")
      val () = checkStringList "tab before digits and symbols"
                 (["\t", "12", "\t", "!?"], X.pretokenize "\t12\t!?")

      val () = section "any byte string is accepted"
      val () = checkStringList "lone byte 255" (["\255"], X.pretokenize "\255")
      val () = checkStringList "truncated sequence between words"
                 (["a", " \195", " b"], X.pretokenize "a \195 b")
      val () = checkStringList "overlong and surrogate forms"
                 (["x", "\192\128", "y", "\237\160\128", "z"],
                  X.pretokenize "x\192\128y\237\160\128z")
      val () = checkStringList "valid multi-byte characters stay whole"
                 (["cat", " \240\159\144\177"], X.pretokenize "cat \240\159\144\177")
      val bytesTok =
        X.make { vocab = List.tabulate
                           (256, fn b => (Unicode.encodeUtf8 [X.byteToUnicode b], b)),
                 merges = [] }
      val allBytes = String.implode (List.tabulate (256, Char.chr))
      val () = checkIntList "encode all 256 bytes"
                 (List.tabulate (256, fn b => b), X.encode bytesTok allBytes)
      val () = check "decode o encode = id on bytes in descending order"
                 (let val s = String.implode (List.rev (String.explode allBytes))
                  in X.decode bytesTok (X.encode bytesTok s) = s end)

      val () = section "core BPE algorithm (custom vocab, hand-derived)"
      val tok = X.make
                  { vocab  = [("a",0),("b",1),("c",2),("ab",3),("abc",4),("d",5)],
                    merges = [("a","b"), ("ab","c")] }
      val () = checkIntList "encode abc  = [abc]"        ([4],   X.encode tok "abc")
      val () = checkIntList "encode ab   = [ab]"         ([3],   X.encode tok "ab")
      val () = checkIntList "encode d    = [d]"          ([5],   X.encode tok "d")
      val () = checkIntList "encode ba   = [b,a] (no merge)" ([1,0], X.encode tok "ba")
      val () = checkIntList "encode abcd = [abc,d]"      ([4,5], X.encode tok "abcd")
      val () = checkString  "decode [4]     = abc"       ("abc",  X.decode tok [4])
      val () = checkString  "decode [1,0]   = ba"        ("ba",   X.decode tok [1,0])
      val () = checkString  "decode [4,5]   = abcd"      ("abcd", X.decode tok [4,5])

      val () = section "fromGpt2 (parse vocab.json + merges.txt contents)"
      val tok2 = X.fromGpt2 { vocab  = "{\"a\":0,\"b\":1,\"ab\":2}",
                              merges = "#version: 0.2\na b\n" }
      val () = checkIntList "fromGpt2 encode ab = [ab]" ([2], X.encode tok2 "ab")
      val () = checkString  "fromGpt2 decode [2] = ab"  ("ab", X.decode tok2 [2])

      (* the official vocab.json escapes non-ASCII keys: "\u0120" is the space *)
      val esc = X.fromGpt2 { vocab = "{\"\\u0120\":220,\"a\":64,\"\\u0120a\":257}",
                             merges = "" }
      val raw = X.fromGpt2 { vocab = "{\"\196\160\":220,\"a\":64,\"\196\160a\":257}",
                             merges = "\196\160 a\n" }
      val () = checkIntList "escaped key: encode \" a\"" ([220,64], X.encode esc " a")
      val () = checkString  "escaped key: decode [220]"  (" ", X.decode esc [220])
      val () = checkIntList "raw UTF-8 key: encode \" a\"" ([257], X.encode raw " a")

      (* only the first line is a header; "# #" is a merge like any other *)
      val hashVocab = "{\"#\":2,\"##\":2235,\"a\":64,\"#a\":7}"
      fun hashes merges = X.encode (X.fromGpt2 { vocab = hashVocab, merges = merges })
      val () = checkIntList "merge \"# #\" after the header"
                 ([2235], hashes "#version: 0.2\n# #\n" "##")
      val () = checkIntList "merge \"# #\" keeps its rank"
                 ([2235,64], hashes "#version: 0.2\r\n# #\r\n# a\r\n" "##a")
      val () = checkIntList "no header at all"
                 ([2235], hashes "a a\n# #\n" "##")

      val () = section "GPT-2 conformance (real slice; ids from tiktoken)"
      val g = X.make { vocab = Golden.vocab, merges = Golden.merges }
      val () = check "vocabSize = slice size" (X.vocabSize g = length Golden.vocab)
      fun eachCase (_, []) = ()
        | eachCase (i, (p, ids) :: rest) =
            ( checkIntList ("encode #" ^ Int.toString i ^ " matches tiktoken")
                           (ids, X.encode g p)
            ; checkString  ("decode #" ^ Int.toString i ^ " round-trips")
                           (p, X.decode g ids)
            ; eachCase (i + 1, rest) )
      val () = eachCase (0, Golden.cases)
    in
      Harness.run ()
    end
end
