with Ada.Command_Line;
with Ada.Text_IO;
with Lw;
with Lw.Cells;
with Lw.Cells.Writer;
with Lw.Heaps;
with Lw.Images;
with Lw.Images.Reader;
with Lw.Images.Round_Trip;
with Lw.Images.Writer;

procedure Cells_Units is

   use type Lw.Images.Status;
   use type Lw.I64;
   use type Lw.U16;
   use type Lw.U8;
   use type Lw.Bytes;
   use Lw.Cells;

   Failures : Natural := 0;

   procedure Expect (Holds : Boolean; What : String) is
   begin
      if Holds then
         Ada.Text_IO.Put_Line ("ok   " & What);
      else
         Ada.Text_IO.Put_Line ("FAIL " & What);
         Failures := Failures + 1;
      end if;
   end Expect;

   function Int_Cell (W : Word; Value : Lw.U32) return Cell is
     ((K => Code (Int), Lead => Word'Pos (W), Tag => 0, A => Value, B => 0));

   function Text_Cell (P : Prefix; First : Lw.U32; Length : Lw.U32) return Cell is
     ((K => Code (Text), Lead => Prefix'Pos (P), Tag => 0, A => First, B => Length));

   function Run_Cell (K : Kind; First : Lw.U32; Count : Lw.U32) return Cell is
     ((K => Code (K), Lead => 0, Tag => 0, A => First, B => Count));

   Pool : constant Lw.Bytes :=
     [Character'Pos ('a'), Character'Pos ('b'), Character'Pos ('c'), Character'Pos ('d'), Character'Pos ('e'),
      Character'Pos ('x'), Character'Pos ('y'), Character'Pos ('z'), Character'Pos ('q'), Character'Pos ('h'),
      Character'Pos ('e'), Character'Pos ('l'), Character'Pos ('l'), Character'Pos ('o'), Character'Pos ('s'),
      Character'Pos ('e'), Character'Pos ('c'), Character'Pos ('0'), 16#de#, 16#ad#, 16#be#, 16#ef#];

   List_Bytes : constant Lw.Bytes :=
     [16#12#, 16#34#, 16#56#, 16#78#, 16#9a#, 16#bc#, 16#de#, 16#61#, 16#62#, 16#03#, 16#63#, 16#64#, 16#65#,
      16#78#, 16#79#, 16#7a#, 16#07#, 16#71#];

   Hello : constant Lw.Bytes := [16#68#, 16#65#, 16#6c#, 16#6c#, 16#6f#];

   LVSR : constant := 16#4c56_5352#;
   Vers : constant := 16#7665_7273#;

   Doc : constant Store (0 .. 37) :=
     [0  => Int_Cell (U8_Word, 7),
      1  => Text_Cell (No_Prefix, 8, 1),
      2  => Int_Cell (U8_Word, 16#12#),
      3  => Int_Cell (Be16_Word, 16#3456#),
      4  => Int_Cell (Be32_Word, 16#789a_bcde#),
      5  => Text_Cell (No_Prefix, 0, 2),
      6  => Text_Cell (Pascal, 2, 3),
      7  => (K => Code (Opaque), Lead => 0, Tag => 0, A => 5, B => 3),
      8  => Run_Cell (List, 0, 2),
      9  => Int_Cell (Be32_Word, 10),
      10 => Int_Cell (Be32_Word, 0),
      11 => Run_Cell (List, 2, 7),
      12 => Text_Cell (Pascal, 14, 4),
      13 => Int_Cell (Be32_Word, 11),
      14 => Int_Cell (Be32_Word, 0),
      15 => Text_Cell (No_Prefix, 9, 5),
      16 => Int_Cell (Be32_Word, 12),
      17 => Int_Cell (Be32_Word, 5),
      18 => Int_Cell (U8_Word, 16#5a#),
      19 => Run_Cell (Section, 9, 4),
      20 => Run_Cell (Section, 13, 3),
      21 => Run_Cell (Section, 16, 3),
      22 => Run_Cell (Block, LVSR, 2),
      23 => Run_Cell (Block, Vers, 1),
      24 => Int_Cell (Be16_Word, 3),
      25 => Int_Cell (Be32_Word, 16#4c56_494e#),
      26 => Int_Cell (Be32_Word, 16#4c42_5657#),
      27 => Int_Cell (Be32_Word, 0),
      28 => Int_Cell (Be32_Word, 0),
      29 => Int_Cell (Be32_Word, 32),
      30 => Run_Cell (List, 0, 0),
      31 => Run_Cell (List, 0, 0),
      32 => Run_Cell (List, 22, 2),
      33 => Run_Cell (List, 19, 3),
      34 => Run_Cell (List, 0, 0),
      35 => Run_Cell (List, 0, 0),
      36 => Run_Cell (List, 0, 0),
      37 => Run_Cell (Image, 24, 13)];

   Root : constant Lw.Position := 37;
   Image_Length : constant := 221;

   procedure Test_List_Put is
      B : Lw.Bytes (0 .. List_Bytes'Length + 1) := [others => 16#ee#];
   begin
      Expect (Lw.Cells.Writer.Measure (Doc, 11) = List_Bytes'Length, "a list cell measures the sum of its children");
      Lw.Cells.Writer.Put (Doc, Pool, 11, B, 1);
      Expect (B (1 .. List_Bytes'Length) = List_Bytes, "a list cell writes u8, be16, be32, texts, opaque and a nested list");
      Expect (B (0) = 16#ee# and then B (B'Last) = 16#ee#, "a list cell writes nothing outside its extent");
   end Test_List_Put;

   procedure Test_Emit_Parse is
      B : Lw.Bytes (0 .. Image_Length - 1) := [others => 16#ee#];
      Sec_Rels : Lw.Words (0 .. 7);
      Name_Offsets : Lw.Words (0 .. 7);
      Order : Lw.Words (0 .. 7);
      Result : Lw.Images.Status;
      S : Store (0 .. 63);
      Parsed_Pool : Lw.Bytes (0 .. 255);
      Scratch : Lw.Bytes (0 .. Image_Length - 1);
      Again : Lw.Bytes (0 .. Image_Length - 1) := [others => 0];
      Cell_Count : Lw.Offset;
      Byte_Count : Lw.Offset;
      Parsed_Root : Lw.Position;
      Emitted : Lw.Images.Status;
      Short : Lw.Bytes (0 .. Image_Length - 2);
      Info : constant Lw.Offset := 76;
      Kids : Store (0 .. 63);
      Counts : Lw.Heaps.Tally := Lw.Heaps.Empty_Tally;
   begin
      Lw.Images.Writer.Emit (Doc, Pool, Root, Short, Sec_Rels, Name_Offsets, Result);
      Expect (Result = Lw.Images.Wrong_Size, "emit refuses a buffer one byte short");
      Lw.Images.Writer.Emit (Doc, Pool, Root, B, Sec_Rels, Name_Offsets, Result);
      Expect (Result = Lw.Images.Ok, "emit takes a document whose bodies are a list, unprefixed text and a u8 word");
      Expect (B (36 .. 36 + List_Bytes'Length - 1) = List_Bytes, "the list body follows its length word");
      Expect (B (32 .. 35) = [0, 0, 0, List_Bytes'Length], "the list body's length word is its measured size");
      Expect (B (60 .. 64) = Hello, "the unprefixed text body is its bytes alone");
      Expect (B (72 .. 72) = [16#5a#], "the u8 body is one byte");
      Expect (B (Info .. Info + 31) = B (0 .. 31), "the header copy repeats the header");
      Lw.Images.Reader.Parse (B, S, Cell_Count, Parsed_Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids,
                              Counts, Scratch, Parsed_Root, Result);
      Expect (Result = Lw.Images.Ok, "the emitted image parses through the gate");
      Lw.Images.Round_Trip (B, S, Cell_Count, Parsed_Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids,
                            Counts, Scratch, Parsed_Root, Result, Again, Emitted);
      Expect (Result = Lw.Images.Ok and then Emitted = Lw.Images.Ok and then Again = B,
              "the round trip of the emitted image returns it");
   end Test_Emit_Parse;

   procedure Test_Deviations is
      Stale : constant Lw.Bytes (0 .. 31) := [others => 16#5c#];
      Wide_Pool : constant Lw.Bytes := Pool & Stale;
      Varied : Store := Doc;
      Copy_At : constant Lw.U32 := Lw.U32 (Pool'Length);
      Trailer_At : constant Lw.U32 := 18;
      Length : constant := Image_Length - 3 + 4;
      B : Lw.Bytes (0 .. Length - 1) := [others => 16#ee#];
      Sec_Rels : Lw.Words (0 .. 7);
      Name_Offsets : Lw.Words (0 .. 7);
      Order : Lw.Words (0 .. 7);
      Result : Lw.Images.Status;
      S : Store (0 .. 63);
      Parsed_Pool : Lw.Bytes (0 .. 255);
      Scratch : Lw.Bytes (0 .. Length - 1);
      Again : Lw.Bytes (0 .. Length - 1) := [others => 0];
      Cell_Count : Lw.Offset;
      Byte_Count : Lw.Offset;
      Parsed_Root : Lw.Position;
      Emitted : Lw.Images.Status;
      Info : constant Lw.Offset := 73;
      Words_Cell : Lw.Bytes (0 .. 33) := [others => 0];
      Parts : Lw.Offset;
      Kids : Store (0 .. 63);
      Counts : Lw.Heaps.Tally := Lw.Heaps.Empty_Tally;
   begin
      Varied (34) := (K => Code (Typed_Array), Lead => 4, Tag => Byte_Order'Pos (Big), A => Copy_At, B => 32);
      Varied (35) := Int_Cell (Be32_Word, 0);
      Varied (36) := (K => Code (Opaque), Lead => 0, Tag => 0, A => Trailer_At, B => 4);
      Lw.Cells.Writer.Put (Varied, Wide_Pool, 34, Words_Cell, 1);
      Expect (Words_Cell (1 .. 32) = Stale and then Words_Cell (0) = 0 and then Words_Cell (33) = 0,
              "a typed array cell writes its bytes");
      Lw.Images.Writer.Emit (Varied, Wide_Pool, Root, B, Sec_Rels, Name_Offsets, Result);
      Expect (Result = Lw.Images.Ok, "emit takes a stored copy, a stored pad and a trailer");
      Expect (B (72) = 16#5a# and then B (16 .. 19) = [0, 0, 0, Lw.U8 (Info)],
              "a stored pad of zero puts the info area right after the last body");
      Expect (B (Info .. Info + 31) = Stale, "a stored copy replaces the header copy");
      Expect (B (B'Last - 3 .. B'Last) = [16#de#, 16#ad#, 16#be#, 16#ef#], "the trailer follows the name table");
      Expect (B (20 .. 23) = [0, 0, 0, 16#91#], "the info size word stops before the trailer");
      Lw.Images.Round_Trip (B, S, Cell_Count, Parsed_Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids,
                            Counts, Scratch, Parsed_Root, Result, Again, Emitted);
      Expect (Result = Lw.Images.Ok and then Emitted = Lw.Images.Ok and then Again = B,
              "an image with all three deviations round-trips");
      if Result = Lw.Images.Ok then
         Parts := First (S (Parsed_Root));
         Expect (Kind_Of (S (Parts + Lw.Images.Image_Part'Pos (Lw.Images.Info_Header))) = Typed_Array
                 and then Kind_Of (S (Parts + Lw.Images.Image_Part'Pos (Lw.Images.Info_Pad))) = Int
                 and then Kind_Of (S (Parts + Lw.Images.Image_Part'Pos (Lw.Images.Trailer))) = Opaque,
                 "parse stores the three deviations");
      end if;
   end Test_Deviations;

   Heap_Pool : constant Lw.Bytes :=
     [16#68#, 16#65#, 16#6c#, 16#6c#, 16#6f#, 16#61#, 16#62#, 16#63#, 16#00#, 16#07#, 16#00#, 16#08#, 16#00#, 16#09#,
      16#78#, 16#79#, 16#7a#];

   function Rec (K : Kind; Lead : Lw.U8; Tag : Lw.U16; A : Lw.U32; B : Lw.U32 := 0) return Cell is
     ((K => Code (K), Lead => Lead, Tag => Tag, A => A, B => B));

   Alternate_Bit : constant Lw.U16 := 16#100#;
   Short_Words : constant Lw.U16 := 16#a00#;
   Oid_Words : constant Lw.U16 := 16#c00#;

   Heap_Doc : constant Store (0 .. 19) :=
     [0  => Rec (Item, 16#fd#, 0, 16#9000#),
      1  => Rec (Item, 16#fe#, 0, 16#0102#),
      2  => Rec (Open, 16#11#, 16#09#, 16#0001#, 16#0002#),
      3  => Rec (Open, 16#10#, 16#01#, 16#1234#, 16#0005#),
      4  => Rec (Scalar, 16#24#, 16#33#, 16#7f#),
      5  => Rec (Scalar, 16#84#, 16#01#, 16#0102_0304#),
      6  => Rec (Scalar, 16#02#, 16#fe#, 16#0b0c_0d0e#, 16#0a#),
      7  => Rec (Counted, 16#c5#, 16#50#, 0, 5),
      8  => Rec (Counted_Text, 16#c4#, 16#22# + Alternate_Bit, 5, 3),
      9  => Rec (Rect, 16#c4#, 16#2d#, 16#0001_0002#, 16#0003_0004#),
      10 => Rec (Real, 16#c5#, 16#f5#, 16#3ff0_0000#, 0),
      11 => Rec (Ref, 16#14#, 16#02#, 16#9000#),
      12 => Rec (Ref, 16#14#, 16#02# + Alternate_Bit, 16#42#),
      13 => Rec (Words, 16#01#, 16#05# + Short_Words, 8, 4),
      14 => Rec (Words, 16#03#, 16#06# + Oid_Words, 12, 2),
      15 => Rec (Typed_List, 16#00#, 16#08#, 0, 2),
      16 => Rec (Nest, 16#09#, 16#07#, 3, 13),
      17 => Rec (Nest, 0, 0, 2, 1),
      18 => Rec (Opaque, 0, 0, 14, 3),
      19 => Rec (Heap, 0, 0, 16, 3)];

   Heap_Bytes : constant Lw.Bytes :=
     [16#00#, 16#00#, 16#00#, 16#7c#,
      16#10#, 16#01#, 16#02#, 16#fe#, 16#12#, 16#34#, 16#fd#, 16#00#, 16#05#,
      16#24#, 16#33#, 16#7f#,
      16#84#, 16#01#, 16#01#, 16#02#, 16#03#, 16#04#,
      16#02#, 16#fe#, 16#0a#, 16#0b#, 16#0c#, 16#0d#, 16#0e#,
      16#c5#, 16#50#, 16#05#, 16#68#, 16#65#, 16#6c#, 16#6c#, 16#6f#,
      16#c4#, 16#22#, 16#ff#, 16#00#, 16#03#, 16#61#, 16#62#, 16#63#,
      16#c4#, 16#2d#, 16#08#, 16#00#, 16#01#, 16#00#, 16#02#, 16#00#, 16#03#, 16#00#, 16#04#,
      16#c5#, 16#f5#, 16#08#, 16#3f#, 16#f0#, 16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#00#,
      16#14#, 16#02#, 16#01#, 16#fd#, 16#80#, 16#00#, 16#00#, 16#00#, 16#90#, 16#00#,
      16#14#, 16#02#, 16#01#, 16#fd#, 16#80#, 16#00#, 16#00#, 16#00#, 16#00#, 16#42#,
      16#01#, 16#05#, 16#02#, 16#fb#, 16#00#, 16#07#, 16#00#, 16#08#,
      16#03#, 16#06#, 16#01#, 16#fd#, 16#00#, 16#09#,
      16#00#, 16#08#, 16#02#, 16#fd#, 16#80#, 16#00#, 16#00#, 16#00#, 16#90#, 16#00#, 16#fe#, 16#01#, 16#02#,
      16#09#, 16#07#,
      16#11#, 16#09#, 16#02#, 16#fe#, 16#00#, 16#01#, 16#fd#, 16#00#, 16#02#,
      16#78#, 16#79#, 16#7a#];

   procedure Re_Emit
     (Bytes_In : Lw.Bytes; Out_Bytes : out Lw.Bytes; Counts : in out Lw.Heaps.Tally; Ok : out Boolean)
   is
      S : Store (0 .. 63);
      Kids : Store (0 .. 63);
      Parsed_Pool : Lw.Bytes (0 .. 255);
      Cell_Count : Lw.Offset := 0;
      Byte_Count : Lw.Offset := 0;
      Content : Cell;
   begin
      Ok := True;
      Lw.Heaps.Decode_Body
        (Bytes_In, 0, Bytes_In'Length, S, Cell_Count, Parsed_Pool, Byte_Count, Kids, Content, Counts, True, Ok);
      if not Ok then
         return;
      end if;
      S (Cell_Count) := Content;
      Ok := Lw.Cells.Writer.Measure (S (0 .. Cell_Count), Cell_Count) = Out_Bytes'Length;
      if Ok then
         Lw.Cells.Writer.Put (S (0 .. Cell_Count), Parsed_Pool (0 .. Byte_Count - 1), Cell_Count, Out_Bytes, 0);
      end if;
   end Re_Emit;

   procedure Test_Heap_Kinds is
      B : Lw.Bytes (0 .. Heap_Bytes'Length + 1) := [others => 16#ee#];
      Again : Lw.Bytes (0 .. Heap_Bytes'Length - 1) := [others => 0];
      Counts : Lw.Heaps.Tally := Lw.Heaps.Empty_Tally;
      Stale : Lw.Bytes := Heap_Bytes;
      Damaged : Lw.Bytes := Heap_Bytes;
      Ok : Boolean;
      use type Lw.U64;
   begin
      Expect (Lw.Cells.Writer.Measure (Heap_Doc, 19) = Heap_Bytes'Length, "a heap measures its length word and records");
      Lw.Cells.Writer.Put (Heap_Doc, Heap_Pool, 19, B, 1);
      Expect (B (1 .. Heap_Bytes'Length) = Heap_Bytes,
              "a heap writes every record kind, a closed and an open frame and a tail as the Zig encoder does");
      Expect (B (0) = 16#ee# and then B (B'Last) = 16#ee#, "a heap writes nothing outside its extent");
      Re_Emit (Heap_Bytes, Again, Counts, Ok);
      Expect (Ok and then Again = Heap_Bytes, "a decoded heap emits its bytes again");
      Expect (Counts.Heaps = 1 and then Counts.Nested = 1 and then Counts.Records = 15 and then Counts.Fallbacks = 0
              and then Counts.Tails = 1 and then Counts.Tail_Bytes = 3 and then Counts.Deepest = 1
              and then Counts.Stored_Lengths = 0,
              "the decoder nests the frames, keeps the open one and counts the tail");
      Stale (3) := 16#80#;
      Counts := Lw.Heaps.Empty_Tally;
      Re_Emit (Stale, Again, Counts, Ok);
      Expect (Ok and then Again = Stale and then Counts.Stored_Lengths = 1,
              "a stale length word is stored and the records still nest");
      Damaged (71) := 16#81#;
      Counts := Lw.Heaps.Empty_Tally;
      Re_Emit (Damaged, Again, Counts, Ok);
      Expect (Ok and then Again = Damaged and then Counts.Fallbacks = 1,
              "a record its cell does not reproduce is kept as one opaque cell");
   end Test_Heap_Kinds;

   procedure Test_Heap_Image is
      Bdhb : constant := 16#4244_4862#;
      Varied : Store := Doc;
      Length : constant := Image_Length + 4;
      B : Lw.Bytes (0 .. Length - 1) := [others => 16#ee#];
      Sec_Rels : Lw.Words (0 .. 7);
      Name_Offsets : Lw.Words (0 .. 7);
      Order : Lw.Words (0 .. 7);
      Result : Lw.Images.Status;
      S : Store (0 .. 63);
      Kids : Store (0 .. 63);
      Parsed_Pool : Lw.Bytes (0 .. 255);
      Scratch : Lw.Bytes (0 .. Length - 1);
      Again : Lw.Bytes (0 .. Length - 1) := [others => 0];
      Cell_Count : Lw.Offset;
      Byte_Count : Lw.Offset;
      Parsed_Root : Lw.Position;
      Emitted : Lw.Images.Status;
      Counts : Lw.Heaps.Tally := Lw.Heaps.Empty_Tally;
      use type Lw.U64;
   begin
      Varied (11) := Run_Cell (Heap, 2, 7);
      Varied (22) := Run_Cell (Block, Bdhb, 2);
      Lw.Images.Writer.Emit (Varied, Pool, Root, B, Sec_Rels, Name_Offsets, Result);
      Expect (Result = Lw.Images.Ok and then B (36 .. 39) = [0, 0, 0, List_Bytes'Length],
              "emit writes a heap body with its implied length word");
      Lw.Images.Round_Trip (B, S, Cell_Count, Parsed_Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids,
                            Counts, Scratch, Parsed_Root, Result, Again, Emitted);
      Expect (Result = Lw.Images.Ok and then Emitted = Lw.Images.Ok and then Again = B and then Counts.Heaps = 2,
              "an image whose BDHb bodies are heaps round-trips");
   end Test_Heap_Image;

   procedure Test_Parse_Retry is
      Bdhb : constant := 16#4244_4862#;
      Damaged : Lw.Bytes := Heap_Bytes;
      Body_Pool : Lw.Bytes (0 .. Pool'Length + Heap_Bytes'Length - 1);
      Varied : Store := Doc;
      Length : constant Lw.Offset := Image_Length - 24 + (Heap_Bytes'Length + 7) / 4 * 4;
      B : Lw.Bytes (0 .. Length - 1) := [others => 16#ee#];
      Sec_Rels : Lw.Words (0 .. 7);
      Name_Offsets : Lw.Words (0 .. 7);
      Order : Lw.Words (0 .. 7);
      Result : Lw.Images.Status;
      S : Store (0 .. 127);
      Kids : Store (0 .. 127);
      Parsed_Pool : Lw.Bytes (0 .. 511);
      Scratch : Lw.Bytes (0 .. Length - 1);
      Cell_Count : Lw.Offset;
      Byte_Count : Lw.Offset;
      Parsed_Root : Lw.Position;
      Counts : Lw.Heaps.Tally := Lw.Heaps.Empty_Tally;
      use type Lw.U64;
   begin
      Damaged (71) := 16#81#;
      Body_Pool := Pool & Damaged;
      Varied (11) := (K => Code (Opaque), Lead => 0, Tag => 0, A => Pool'Length, B => Heap_Bytes'Length);
      Varied (22) := Run_Cell (Block, Bdhb, 2);
      Lw.Images.Writer.Emit (Varied, Body_Pool, Root, B, Sec_Rels, Name_Offsets, Result);
      Expect (Result = Lw.Images.Ok, "emit writes an image whose BDHb body holds a record its cell does not reproduce");
      Lw.Images.Reader.Parse
        (B, S, Cell_Count, Parsed_Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids, Counts, Scratch, Parsed_Root,
         Result);
      Expect (Result = Lw.Images.Ok and then Counts.Fallbacks = 1 and then Counts.Heaps = 2,
              "parse retries with the record gate and keeps that record as one opaque cell");
   end Test_Parse_Retry;

   procedure Test_Heap_Frames is
      Bad : Store := Heap_Doc;
      Wide_Pool : Lw.Bytes := Heap_Pool;
      Varied : Store := Doc;
      B : Lw.Bytes (0 .. Image_Length + 3);
      Sec_Rels : Lw.Words (0 .. 7);
      Name_Offsets : Lw.Words (0 .. 7);
      Result : Lw.Images.Status;
   begin
      Expect (Sound (Heap_Doc, Heap_Pool), "a heap of every record kind is sound");
      Bad (0) := Rec (Scalar, 16#24#, 16#33#, 1);
      Expect (not Sound (Bad, Heap_Pool), "a typed list whose child is not an item is not sound");
      Bad := Heap_Doc;
      Bad (16) := Rec (Nest, 16#09#, 16#07#, 4, 12);
      Expect (not Sound (Bad, Heap_Pool), "a nest whose first child is not an open record is not sound");
      Bad (16) := Rec (Nest, 16#09#, 16#07#, 3, 0);
      Expect (not Sound (Bad, Heap_Pool), "a nest without children is not sound");
      Bad := Heap_Doc;
      Bad (19) := Rec (Heap, 1, 0, 16, 3);
      Expect (not Sound (Bad, Heap_Pool), "a heap with a stored length whose first child is not a be32 int is not sound");
      Bad (18) := Int_Cell (Be32_Word, 5);
      Bad (19) := Rec (Heap, 1, 0, 18, 1);
      Expect (Sound (Bad, Heap_Pool), "a heap with a stored length that starts with a be32 int is sound");
      Wide_Pool (12) := 16#80#;
      Expect (not Sound (Heap_Doc, Wide_Pool), "an oid word array with the wide bit in an element is not sound");
      Varied (11) := Run_Cell (Heap, 2, 7);
      Varied (22) := Run_Cell (Block, 16#4244_4862#, 2);
      Varied (8) := Run_Cell (Nest, 0, 2);
      Lw.Images.Writer.Emit (Varied, Pool, Root, B, Sec_Rels, Name_Offsets, Result);
      Expect (Result = Lw.Images.Malformed, "emit refuses a heap holding a nest whose first child is not an open record");
   end Test_Heap_Frames;

   procedure Test_Unsound is
      Bad : Store := Doc;
      B : Lw.Bytes (0 .. Image_Length - 1);
      Sec_Rels : Lw.Words (0 .. 7);
      Name_Offsets : Lw.Words (0 .. 7);
      Result : Lw.Images.Status;
   begin
      Bad (18).A := 16#15a#;
      Lw.Images.Writer.Emit (Bad, Pool, Root, B, Sec_Rels, Name_Offsets, Result);
      Expect (Result = Lw.Images.Malformed, "emit refuses a u8 cell whose value does not fit");
      Bad := Doc;
      Bad (31) := Run_Cell (List, 27, 3);
      Bad (29).A := 1;
      Lw.Images.Writer.Emit (Bad, Pool, Root, B, Sec_Rels, Name_Offsets, Result);
      Expect (Result = Lw.Images.Malformed, "emit refuses a data order that repeats a section");
   end Test_Unsound;

begin
   Test_List_Put;
   Test_Emit_Parse;
   Test_Deviations;
   Test_Heap_Kinds;
   Test_Heap_Image;
   Test_Parse_Retry;
   Test_Heap_Frames;
   Test_Unsound;
   if Failures /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Cells_Units;
