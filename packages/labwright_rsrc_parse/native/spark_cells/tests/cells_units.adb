with Ada.Command_Line;
with Ada.Text_IO;
with Lw;
with Lw.Cells;
with Lw.Cells.Writer;
with Lw.Images;
with Lw.Images.Reader;
with Lw.Images.Round_Trip;
with Lw.Images.Writer;

procedure Cells_Units is

   use type Lw.Images.Status;
   use type Lw.I64;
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
      Character'Pos ('e'), Character'Pos ('c'), Character'Pos ('0')];

   List_Bytes : constant Lw.Bytes :=
     [16#12#, 16#34#, 16#56#, 16#78#, 16#9a#, 16#bc#, 16#de#, 16#61#, 16#62#, 16#03#, 16#63#, 16#64#, 16#65#,
      16#78#, 16#79#, 16#7a#, 16#07#, 16#71#];

   Hello : constant Lw.Bytes := [16#68#, 16#65#, 16#6c#, 16#6c#, 16#6f#];

   LVSR : constant := 16#4c56_5352#;
   Vers : constant := 16#7665_7273#;

   Doc : constant Store (0 .. 34) :=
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
      34 => Run_Cell (Image, 24, 10)];

   Root : constant Lw.Position := 34;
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
      Lw.Images.Reader.Parse (B, S, Cell_Count, Parsed_Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Scratch,
                              Parsed_Root, Result);
      Expect (Result = Lw.Images.Ok, "the emitted image parses through the gate");
      Lw.Images.Round_Trip (B, S, Cell_Count, Parsed_Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Scratch,
                            Parsed_Root, Result, Again, Emitted);
      Expect (Result = Lw.Images.Ok and then Emitted = Lw.Images.Ok and then Again = B,
              "the round trip of the emitted image returns it");
   end Test_Emit_Parse;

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
   Test_Unsound;
   if Failures /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Cells_Units;
