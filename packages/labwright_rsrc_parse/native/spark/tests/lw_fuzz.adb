with Ada.Command_Line;
with Ada.Containers.Vectors;
with Ada.Exceptions;
with Ada.Text_IO;
with System;

with Checks;
with Corpus;
with Harness;
with Lw;           use Lw;
with Lw.Container;
with Lw.Envelope;
with Lw.Octets;
with Lw.Tables;    use Lw.Tables;

procedure Lw_Fuzz is

   use type Corpus.Bytes_Access;
   use type System.Address;

   Interesting : constant Bytes :=
     [16#00#, 16#01#, 16#02#, 16#04#, 16#08#, 16#10#, 16#14#, 16#19#, 16#25#, 16#56#,
      16#58#, 16#7f#, 16#80#, 16#c4#, 16#c5#, 16#c6#, 16#fb#, 16#fd#, 16#fe#, 16#ff#];
   Max_Edits : constant := 4;
   Max_Edit_Payload : constant := 4096;
   Max_Changes : constant := 4;
   Max_Fill : constant := 8;
   Max_Copy : constant := 64;
   Word_Length : constant := 4;
   Random_Prefix : constant := 64;
   Cut_File_Every : constant := 7;
   Cut_Heap_Every : constant := 5;
   Cut_Stream_Every : constant := 5;
   Stray_Edit_Odds : constant := 8;
   Bd_Tag : constant U32 := Harness.Tag_Word ("BDHb");
   Fp_Tag : constant U32 := Harness.Tag_Word ("FPHb");

   Increment : constant U64 := 16#9e37_79b9_7f4a_7c15#;
   First_Multiplier : constant U64 := 16#bf58_476d_1ce4_e5b9#;
   Second_Multiplier : constant U64 := 16#94d0_49bb_1331_11eb#;
   First_Shift : constant := 30;
   Second_Shift : constant := 27;
   Third_Shift : constant := 31;

   type Change is (Flip_Bit, Interesting_Byte, Random_Byte, Fill, Copy, Random_Word);
   type Stage is (Whole_File, Mutated_File, Heap_Body, Stream, Emitted);

   package File_Vectors is new Ada.Containers.Vectors (Positive, Corpus.Bytes_Access);

   function Shorter (Left, Right : Corpus.Bytes_Access) return Boolean is
     (Left'Length < Right'Length or else (Left'Length = Right'Length and then Left.all < Right.all));

   package File_Sorting is new File_Vectors.Generic_Sorting (Shorter);

   State         : U64 := 0;
   Current_File  : Natural := 0;
   Current_Round : Natural := 0;
   Current_Stage : Stage := Whole_File;
   Parsed        : Natural := 0;
   Refused       : Natural := 0;
   Walked        : Natural := 0;
   Streams       : Natural := 0;
   Emits         : Natural := 0;

   function Next return U64 is
      Z : U64;
   begin
      State := State + Increment;
      Z := State;
      Z := (Z xor Shift_Right (Z, First_Shift)) * First_Multiplier;
      Z := (Z xor Shift_Right (Z, Second_Shift)) * Second_Multiplier;
      return Z xor Shift_Right (Z, Third_Shift);
   end Next;

   function Below (Limit : Offset) return Offset is (Offset (Next mod U64 (Limit)));

   function Coin return Boolean is (Next mod 2 = 0);

   procedure Mutate (Data : in out Byte_Array) is
      At_Byte : Offset;
      Run     : Offset;
      From    : Offset;
      Value   : U8;
   begin
      if Data'Length = 0 then
         return;
      end if;
      for Unused in 1 .. 1 + Below (Max_Changes) loop
         At_Byte := Data'First + Below (Data'Length);
         case Change'Val (Below (Change'Pos (Change'Last) + 1)) is
            when Flip_Bit =>
               Data (At_Byte) := Data (At_Byte) xor Shift_Left (1, Natural (Below (U8_Bits)));

            when Interesting_Byte =>
               Data (At_Byte) := Interesting (Below (Interesting'Length));

            when Random_Byte =>
               Data (At_Byte) := U8 (Next mod 2 ** U8_Bits);

            when Fill =>
               Run := Offset'Min (Data'Last - At_Byte + 1, 1 + Below (Max_Fill));
               Value := Interesting (Below (Interesting'Length));
               Data (At_Byte .. At_Byte + Run - 1) := [others => Value];

            when Copy =>
               Run := Offset'Min (Data'Last - At_Byte + 1, 1 + Below (Max_Copy));
               From := Data'First + Below (Data'Length - Run + 1);
               for I in 0 .. Run - 1 loop
                  Data (At_Byte + I) := Data (From + I);
               end loop;

            when Random_Word =>
               Run := Offset'Min (Data'Last - At_Byte + 1, Word_Length);
               for I in 0 .. Run - 1 loop
                  Data (At_Byte + I) := U8 (Next mod 2 ** U8_Bits);
               end loop;
         end case;
      end loop;
   end Mutate;

   procedure Mutate_Info (Data : in out Bytes) is
      Info_Offset : Offset;
   begin
      if Data'Length < Container.Header_Size then
         return;
      end if;
      Info_Offset := Offset (Octets.Be32 (Data, Container.Info_Offset_At));
      if Info_Offset >= Data'Length then
         Mutate (Data);
      elsif Coin then
         Mutate (Data (0 .. Container.Header_Size - 1));
      else
         Mutate (Data (Info_Offset .. Data'Last));
      end if;
   end Mutate_Info;

   procedure Check (Outcome : Harness.Outcome) is
   begin
      if (Outcome.Result = Ok) /= (Outcome.Block /= System.Null_Address) then
         raise Checks.Inconsistent with "the status and the block disagree";
      end if;
      if Outcome.Result = Ok then
         declare
            Doc : constant Bytes (0 .. Harness.Block_Size (Outcome.Block) - 1)
            with Import, Address => Outcome.Block;
         begin
            Checks.Check_Doc (Doc);
         end;
      end if;
   end Check;

   procedure Fuzz_Emit (Doc : Bytes; Block : System.Address) is
      Count    : constant Offset := Below (Max_Edits + 1);
      Sections : constant Offset :=
        (if Harness.Column_Length (Doc, Col_Container_Format_Version) = 0
         then 0
         else Harness.Column_Length (Doc, Col_Section_Sec_Rel));
      Edits    : Tables.Edits (0 .. Count - 1);
      Payloads : Bytes (0 .. Max_Edits * Max_Edit_Payload - 1) := [others => 0];
      Used     : Offset := 0;
      Length   : Offset;
      Outcome  : Harness.Outcome;
   begin
      for Edit of Edits loop
         Length := Below (Max_Edit_Payload);
         for I in 0 .. Offset'Min (Length, Random_Prefix) - 1 loop
            Payloads (Used + I) := U8 (Next mod 2 ** U8_Bits);
         end loop;
         Edit :=
           (Sec_Rel =>
              (if Sections /= 0 and then Below (Stray_Edit_Odds) /= 0
               then Harness.Cell (Doc, Col_Section_Sec_Rel, Below (Sections))
               else U32 (Next mod 2 ** 32)),
            Len     => U32 (Length),
            Flags   => (if Coin then Edit_Flag_Deflate else 0));
         Used := Used + Length;
      end loop;
      Outcome := Harness.Emit (Block, Edits, Payloads, U64 (Used), (if Coin then Emit_Flag_Realign else 0));
      if (Outcome.Result = Ok) /= (Outcome.Block /= System.Null_Address) then
         raise Checks.Inconsistent with "the status and the emitted block disagree";
      end if;
      if Outcome.Result /= Ok then
         return;
      end if;
      Emits := Emits + 1;
      declare
         File  : constant Bytes := Harness.Emitted (Outcome.Block);
         Again : constant Harness.Outcome := Harness.Parse (File, Flags => Parse_Flag_Heaps);
      begin
         Harness.Free (Outcome.Block);
         Check (Again);
         Harness.Free (Again.Block);
      end;
   end Fuzz_Emit;

   procedure Fuzz_File (File : Bytes; Round : Natural) is
      Held    : Corpus.Bytes_Access := new Bytes'(File);
      Copy    : Bytes renames Held.all;
      Length  : Offset := Copy'Length;
      Outcome : Harness.Outcome;
   begin
      if Round mod 2 = 0 then
         Mutate_Info (Copy);
      else
         Mutate (Copy);
      end if;
      if Round mod Cut_File_Every = Cut_File_Every - 1 then
         Length := Below (Length + 1);
      end if;
      Outcome := Harness.Parse (Copy, Length, Parse_Flag_Heaps);
      Corpus.Free (Held);
      Check (Outcome);
      if Outcome.Result /= Ok then
         Refused := Refused + 1;
         return;
      end if;
      Parsed := Parsed + 1;
      Current_Stage := Emitted;
      declare
         Doc : constant Bytes (0 .. Harness.Block_Size (Outcome.Block) - 1) with Import, Address => Outcome.Block;
      begin
         Fuzz_Emit (Doc, Outcome.Block);
      end;
      Harness.Free (Outcome.Block);
   end Fuzz_File;

   procedure Fuzz_Heap (Section_Body : Bytes; Tag : U32; Round : Natural) is
      Held    : Corpus.Bytes_Access := new Bytes'(Section_Body);
      Copy    : Bytes renames Held.all;
      Length  : Offset := Copy'Length;
      Outcome : Harness.Outcome;
   begin
      Mutate (Copy);
      if Round mod Cut_Heap_Every = Cut_Heap_Every - 1 then
         Length := Below (Length + 1);
      end if;
      Outcome :=
        Harness.Parse_Sections
          (Copy (0 .. Length - 1),
           Harness.No_Bytes,
           [0 =>
              (Tag        => Tag,
               Index      => 0,
               Sec_Rel    => 0,
               Stored_At  => 0,
               Stored_Len => U32 (Length),
               Body_At    => 0,
               Body_Len   => U32 (Length),
               Compressed => 0)],
           Parse_Flag_Heaps);
      Corpus.Free (Held);
      if Outcome.Result /= Ok then
         raise Checks.Inconsistent with "a loose heap inside its bytes was refused: " & Outcome.Result'Image;
      end if;
      Check (Outcome);
      Harness.Free (Outcome.Block);
      Walked := Walked + 1;
   end Fuzz_Heap;

   procedure Fuzz_Stream (File : Bytes; Stored_At : Offset; Stored_Length : Offset; Round : Natural) is
      Held    : Corpus.Bytes_Access := new Bytes'(File);
      Copy    : Bytes renames Held.all;
      First   : constant Offset := Stored_At + Envelope.Stream_At + Envelope.Header_Length;
      Last    : constant I64 := Stored_At + Stored_Length - 1;
      Length  : Offset := Copy'Length;
      Outcome : Harness.Outcome;
   begin
      if First > Last then
         Corpus.Free (Held);
         return;
      end if;
      Mutate (Copy (First .. Last));
      if Round mod Cut_Stream_Every = 0 then
         Length := Stored_At + Below (Stored_Length + 1);
      end if;
      Outcome := Harness.Parse (Copy, Length, Parse_Flag_Heaps);
      Corpus.Free (Held);
      Check (Outcome);
      Harness.Free (Outcome.Block);
      Streams := Streams + 1;
   end Fuzz_Stream;

   procedure Fuzz (File : Bytes; Rounds : Natural) is
      Whole : constant Harness.Outcome := Harness.Parse (File, Flags => Parse_Flag_Heaps);
   begin
      Current_Stage := Whole_File;
      Check (Whole);
      if Whole.Result /= Ok then
         return;
      end if;
      declare
         Doc : constant Bytes (0 .. Harness.Block_Size (Whole.Block) - 1) with Import, Address => Whole.Block;
      begin
         for Round in 0 .. Rounds - 1 loop
            Current_Round := Round;
            Current_Stage := Mutated_File;
            Fuzz_File (File, Round);
            for Row in 0 .. Harness.Column_Length (Doc, Col_Section_Tag) - 1 loop
               if Harness.Cell (Doc, Col_Section_Tag, Row) in Bd_Tag | Fp_Tag
                 and then Harness.Cell (Doc, Col_Section_Body_Len, Row) /= 0
               then
                  Current_Stage := Heap_Body;
                  Fuzz_Heap (Harness.Section_Body (Doc, Row), Harness.Cell (Doc, Col_Section_Tag, Row), Round);
               end if;
               if Harness.Cell (Doc, Col_Section_Compressed, Row) /= 0 then
                  Current_Stage := Stream;
                  Fuzz_Stream
                    (File,
                     Offset (Harness.Cell (Doc, Col_Section_Stored_At, Row)),
                     Offset (Harness.Cell (Doc, Col_Section_Stored_Len, Row)),
                     Round);
               end if;
            end loop;
         end loop;
      end;
      Harness.Free (Whole.Block);
   end Fuzz;

   Files  : File_Vectors.Vector;
   Rounds : Natural := 1;
   Seed   : U64 := 0;
   Stride : Positive := 1;
   Index  : Natural;

begin
   if Ada.Command_Line.Argument_Count < 1 then
      Ada.Text_IO.Put_Line ("usage: lw_fuzz <directory> [rounds] [seed] [stride]");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
      return;
   end if;
   if Ada.Command_Line.Argument_Count >= 2 then
      Rounds := Natural'Value (Ada.Command_Line.Argument (2));
   end if;
   if Ada.Command_Line.Argument_Count >= 3 then
      Seed := U64'Value (Ada.Command_Line.Argument (3));
   end if;
   if Ada.Command_Line.Argument_Count >= 4 then
      Stride := Positive'Value (Ada.Command_Line.Argument (4));
   end if;
   for Path of Corpus.List (Ada.Command_Line.Argument (1), Snippets => False) loop
      Files.Append (Corpus.Read (Path));
   end loop;
   File_Sorting.Sort (Files);
   State := Seed;
   Index := Natural (Seed mod U64 (Stride));
   while Index < Natural (Files.Length) loop
      Current_File := Index;
      Fuzz (Files (Index + 1).all, Rounds);
      Index := Index + Stride;
   end loop;
   for File of Files loop
      Corpus.Free (File);
   end loop;
   Ada.Text_IO.Put_Line
     ("files=" & Files.Length'Image & " parsed=" & Parsed'Image & " refused=" & Refused'Image & " heaps_walked="
      & Walked'Image & " streams_parsed=" & Streams'Image & " emitted=" & Emits'Image & " column_sum="
      & Checks.Column_Sum'Image);
exception
   when Error : others =>
      Ada.Text_IO.Put_Line
        ("fuzz case: file" & Current_File'Image & " round" & Current_Round'Image & " stage " & Current_Stage'Image
         & ": " & Ada.Exceptions.Exception_Information (Error));
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
end Lw_Fuzz;
