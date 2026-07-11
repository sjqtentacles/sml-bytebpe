(* demo.sml - GPT-2 byte-level BPE tokenizer walkthrough: byte<->unicode
   round-trip, the fixed pre-tokenizer regex, and a tiny hand-built
   vocabulary/merge table that BPE-encodes and decodes "banana". Deterministic:
   identical output on every run and both compilers. *)

structure T = Bytebpe

fun ints xs = "[" ^ String.concatWith "," (List.map Int.toString xs) ^ "]"
fun strs xs = "[" ^ String.concatWith "," (List.map (fn s => "\"" ^ s ^ "\"") xs) ^ "]"

val () = print "GPT-2 byte<->unicode map:\n"
val () = List.app
  (fn b => print ("  byteToUnicode " ^ Int.toString b ^ " = " ^ Int.toString (T.byteToUnicode b)
                  ^ "  (unicodeToByte back = " ^ Int.toString (T.unicodeToByte (T.byteToUnicode b)) ^ ")\n"))
  [65, 255]

val () = print "\nPre-tokenize \"banana time\":\n"
val pieces = T.pretokenize "banana time"
val () = print ("  " ^ strs pieces ^ "\n")

val () = print "\nTiny hand-built tokenizer (vocab a/b/n/an, merge a+n):\n"
val vocab = [("a", 0), ("b", 1), ("n", 2), ("an", 3)]
val merges = [("a", "n")]
val tok = T.make {vocab = vocab, merges = merges}
val () = print ("  vocabSize = " ^ Int.toString (T.vocabSize tok) ^ "\n")

val ids = T.encode tok "banana"
val () = print ("  encode \"banana\" = " ^ ints ids ^ "\n")

val text = T.decode tok ids
val () = print ("  decode " ^ ints ids ^ " = \"" ^ text ^ "\"\n")
val () = print ("  decode o encode = id: " ^ Bool.toString (text = "banana") ^ "\n")
