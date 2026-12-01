with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with System;

with Harness;       use Harness;
with Lw;            use Lw;
with Lw.Container;
with Lw.Document;
with Lw.Envelope;
with Lw.Octets;
with Lw.Reader;
with Lw.Records;
with Lw.Tables;     use Lw.Tables;
with Lw.Texts;

procedure Lw_Tests is

   use type System.Address;
   use Block_Vectors;
   use Section_Vectors;

   Failed_Expectation : exception;

   Passed : Natural := 0;
   Failed : Natural := 0;

   Block_List_Rel : constant Offset := Container.Min_Block_List_Rel;

   procedure Expect (Condition : Boolean; What : String) is
   begin
      if not Condition then
         raise Failed_Expectation with What;
      end if;
   end Expect;

   procedure Run (Name : String; Test : not null access procedure) is
   begin
      Test.all;
      Passed := Passed + 1;
   exception
      when Error : others =>
         Failed := Failed + 1;
         Ada.Text_IO.Put_Line ("FAILED " & Name & ": " & Ada.Exceptions.Exception_Information (Error));
   end Run;

   function Parsed (File : Bytes) return Bytes is
      Result : constant Outcome := Parse (File);
   begin
      Expect (Result.Result = Ok, "parse is " & Result.Result'Image);
      return Doc : constant Bytes := Contents (Result.Block) do
         Free (Result.Block);
      end return;
   end Parsed;

   function Info_At (File : Bytes) return Offset is (Octets.Word (File, Container.Info_Offset_At));

   function With_Word (File : Bytes; At_Offset : Offset; Value : Offset) return Bytes is
   begin
      return Changed : Bytes := File do
         Octets.Put_Be32 (Changed, At_Offset, U32 (Value));
      end return;
   end With_Word;

   function Layout_Status (File : Bytes; Detail : out U64) return Status is
      L      : Container.Info_Layout;
      Result : Status;
   begin
      Container.Read_Info_Layout (File, L, Result, Detail);
      return Result;
   end Layout_Status;

   function Layout_Of (File : Bytes) return Container.Info_Layout is
      L      : Container.Info_Layout;
      Result : Status;
      Detail : U64;
   begin
      Container.Read_Info_Layout (File, L, Result, Detail);
      Expect (Result = Ok, "layout is " & Result'Image);
      return L;
   end Layout_Of;

   function Emit_Of (File : Bytes; Edits : Tables.Edits; Payloads : Bytes; Flags : U32) return Bytes is
      Doc    : constant Outcome := Parse (File);
      Result : Outcome;
   begin
      Expect (Doc.Result = Ok, "parse is " & Doc.Result'Image);
      Result := Emit (Doc.Block, Edits, Payloads, Flags);
      Free (Doc.Block);
      Expect (Result.Result = Ok, "emit is " & Result.Result'Image);
      return Bytes_Out : constant Bytes := Emitted (Result.Block) do
         Free (Result.Block);
      end return;
   end Emit_Of;

   function Emit_Status
     (File : Bytes; Edits : Tables.Edits; Payloads : Bytes; Payloads_Length : U64; Flags : U32; Detail : out U64)
      return Status
   is
      Doc    : constant Outcome := Parse (File);
      Result : Outcome;
   begin
      Expect (Doc.Result = Ok, "parse is " & Doc.Result'Image);
      Result := Emit (Doc.Block, Edits, Payloads, Payloads_Length, Flags);
      Free (Doc.Block);
      Expect ((Result.Block = System.Null_Address) = (Result.Result /= Ok), "a block comes with success alone");
      Free (Result.Block);
      Detail := Result.Detail;
      return Result.Result;
   end Emit_Status;

   function Accepts (Payload : Bytes) return Boolean is
      Doc : constant Bytes :=
        Parsed
          (Build_Rsrc
             (Block ("BDEx", To_Vector (Payload, 1)) & Block ("vers", To_Vector (Byte_Array'[1, 2], 1))));
   begin
      return Cell (Doc, Col_Section_Compressed, 0) /= 0;
   end Accepts;

   function Declared (Payload : Bytes) return Optional_Offset is (Envelope.Declared_Length (Payload, 0, Payload'Length));

   function Repeated (Value : U8; Count : Offset) return Bytes is
      Result : constant Bytes (0 .. Count - 1) := [others => Value];
   begin
      return Result;
   end Repeated;

   procedure Container_Parses_And_Re_Emits is
      File : constant Bytes := Fixture;
      Doc  : constant Bytes := Parsed (File);
   begin
      Expect (Column_Length (Doc, Col_Container_Format_Version) = 1, "one container row");
      Expect (Cell (Doc, Col_Container_Format_Version, 0) = 3, "format version");
      Expect (Cell (Doc, Col_Container_File_Type, 0) = Tag_Word ("LVIN"), "file type");
      Expect (Cell (Doc, Col_Container_Creator, 0) = Tag_Word ("LBVW"), "creator");
      Expect (Cell (Doc, Col_Container_Data_Offset, 0) = Container.Header_Size, "data offset");
      Expect
        (Cell (Doc, Col_Container_Info_Offset, 0)
         = Cell (Doc, Col_Container_Data_Offset, 0) + Cell (Doc, Col_Container_Data_Size, 0),
         "info follows data");
      Expect (Name (Doc) = Text (Fixture_Name), "name");
      Expect (Cells (Doc, Col_Block_Tag) = [Tag_Word ("LVSR"), Tag_Word ("LIBN"), Tag_Word ("FTAB")], "block tags");
      Expect (Cells (Doc, Col_Block_Section_Count_Minus1) = [1, 0, 0], "block counts");
      Expect (Cells (Doc, Col_Block_Desc_Rel) = [16#28#, 16#28# + 40, 16#28# + 60], "block descriptors");
      Expect
        (Cells (Doc, Col_Section_Tag) = [Tag_Word ("LVSR"), Tag_Word ("LVSR"), Tag_Word ("LIBN"), Tag_Word ("FTAB")],
         "section tags");
      Expect (Cells (Doc, Col_Section_Sec_Rel) = [0, 8, 16, 28], "section offsets");
      Expect (Cells (Doc, Col_Section_Index) = [0, 1, 0, 0], "section indexes");
      Expect (Cells (Doc, Col_Section_Section_Id) = [0, 1, Library_Id, 0], "section ids");
      Expect
        (Cells (Doc, Col_Section_Name_Offset) = [0, Container.Unnamed, 1 + Fixture_Name'Length, Container.Unnamed],
         "name offsets");
      Expect (Cells (Doc, Col_Section_Word16) = [0, 0, Library_Word16, 0], "last words");
      Expect (Section_Name (Doc, 0) = Text (Fixture_Name), "the first section carries the container name");
      Expect (Section_Name (Doc, 1) = No_Bytes, "a section without a name");
      Expect (Section_Name (Doc, 2) = Text (Library_Name), "a named section");
      Expect (Section_Name (Doc, 3) = No_Bytes, "the last section without a name");
      Expect (Stored (Doc, 2) = Text ("My.lvlib"), "stored bytes");
      Expect (Section_Body (Doc, 3) = [9, 9, 9], "body bytes");
      Expect (Column_Length (Doc, Col_Heap_Section) = 0, "no heap rows");
      Expect (Emit_Of (File, No_Edits, No_Bytes, Emit_Flag_Realign) = File, "re-emits itself");
   end Container_Parses_And_Re_Emits;

   procedure Unplaced_Names_Are_Empty is
      File        : Bytes := Fixture;
      Info        : constant Offset := Info_At (File);
      L           : constant Container.Info_Layout := Layout_Of (File);
      Descriptors : constant Offset := Info + L.Descriptors_At;
      Names_At    : constant Offset := L.Descriptors_At + L.Descriptor_Count * Container.Descriptor_Size;
      Names       : constant Offset := L.Info_Length - Names_At;
   begin
      Octets.Put_Be32 (File, Descriptors + Container.Descriptor_Name_Offset_At, U32 (Names));
      Octets.Put_Be32
        (File, Descriptors + Container.Descriptor_Size + Container.Descriptor_Name_Offset_At, U32 (Names - 1));
      File (File'Last) := 1;
      declare
         Doc : constant Bytes := Parsed (File);
      begin
         Expect (Cells (Doc, Col_Section_Name_Len) = [0, 0, Library_Name'Length, 0], "names that do not fit");
         Expect (Name (Doc) = Text (Fixture_Name), "the container name");
      end;
      Octets.Put_Be32 (File, Info + Container.Name_Table_Rel_At, Container.Min_Block_List_Rel - 1);
      declare
         Doc : constant Bytes := Parsed (File);
      begin
         Expect (Cells (Doc, Col_Section_Name_Len) = [0, 0, 0, 0], "no names without a table");
         Expect (Name (Doc) = No_Bytes, "no container name without a table");
      end;
   end Unplaced_Names_Are_Empty;

   procedure Not_A_Container_Is_Refused is
      File     : constant Bytes := Fixture;
      Info     : constant Offset := Info_At (File);
      Zeros    : constant Bytes := Repeated (0, 64);
      Far      : constant Bytes := With_Word (File, Container.Info_Offset_At, File'Length);
      Counted  : constant Bytes := With_Word (File, Info + Block_List_Rel, Container.Max_Block_Count + 1);
      Listed   : constant Bytes := With_Word (File, Info + Container.Block_List_Rel_At, File'Length);
      Swapped  : constant Bytes := With_Word (File, Container.Info_Offset_At, 8);
      Unstamped : Bytes := File;
      Result   : Outcome;
      Detail   : U64;
   begin
      Expect (Parse (Zeros, Length => 10).Result = Too_Small, "too small");
      Expect (Parse (Zeros).Result = Bad_Magic, "bad magic");
      Result := Parse (Far);
      Expect (Result.Result = Info_Offset_Out_Of_Range and then Result.Detail = U64 (File'Length), "info offset");
      Expect (Result.Block = System.Null_Address, "no block on failure");
      Result := Parse (Counted);
      Expect
        (Result.Result = Implausible_Block_Count and then Result.Detail = Container.Max_Block_Count + 1,
         "block count");
      Expect (Parse (Listed).Result = Truncated_Word, "truncated word");
      Expect (Parse (Swapped).Result = Truncated_Word, "truncated word behind a swapped offset");
      Expect (Parse_Without_Detail (Swapped) = Truncated_Word, "a null detail is accepted");
      Expect (Layout_Status (Swapped, Detail) = Region_Order, "region order");
      Expect (Layout_Status (File (0 .. 9), Detail) = Too_Small, "layout too small");
      Unstamped (Info) := 0;
      Expect (Layout_Status (Unstamped, Detail) = Bad_Magic, "unstamped info area");
      Octets.Put_Be32 (Unstamped, Info + Container.Block_List_Rel_At, 16#99999#);
      Expect
        (Layout_Status (Unstamped, Detail) = Implausible_Block_List_Rel and then Detail = 16#99999#,
         "block list offset");
   end Not_A_Container_Is_Refused;

   procedure Edit_Moves_Sections is
      File      : constant Bytes := Fixture;
      Sevens    : constant Bytes := Repeated (7, 8);
      Grown     : constant Bytes := Emit_Of (File, [(Sec_Rel => 0, Len => 8, Flags => 0)], Sevens, 0);
      Moved     : constant Bytes := Parsed (Grown);
      Shrunk    : constant Bytes := Emit_Of (File, [(Sec_Rel => 0, Len => 1, Flags => 0)], [7], Emit_Flag_Realign);
      Realigned : constant Bytes := Parsed (Shrunk);
      Same      : constant Bytes :=
        Emit_Of (File, [(Sec_Rel => 0, Len => 4, Flags => 0)], [1, 2, 3, 4], Emit_Flag_Realign);
   begin
      Expect (Cells (Moved, Col_Section_Sec_Rel) = [0, 12, 20, 32], "moved offsets");
      Expect (Stored (Moved, 0) = Sevens, "edited payload");
      Expect (Stored (Moved, 1) = [5, 6], "second section");
      Expect (Stored (Moved, 2) = Text ("My.lvlib"), "third section");
      Expect (Stored (Moved, 3) = [9, 9, 9], "fourth section");
      Expect
        (Cell (Moved, Col_Container_Data_Size, 0) = Cell (Parsed (File), Col_Container_Data_Size, 0) + 4,
         "data size grows");
      Expect (Cells (Moved, Col_Section_Name_Offset) = Cells (Parsed (File), Col_Section_Name_Offset), "name offsets");
      Expect (Section_Name (Moved, 2) = Text (Library_Name), "a moved section keeps its name");
      Expect (Cells (Realigned, Col_Section_Sec_Rel) = [0, 8, 16, 28], "realigned offsets");
      Expect
        (Shrunk (Container.Header_Size .. Container.Header_Size + 7) = [0, 0, 0, 1, 7, 0, 0, 0], "padding is zero");
      Expect (Same = File, "an edit of equal bytes changes nothing");
   end Edit_Moves_Sections;

   procedure Reader_Reads_The_Cells is
      Doc   : constant Bytes := Parsed (Fixture);
      Valid : Boolean;
   begin
      Reader.Check (Doc, Valid);
      Expect (Valid, "a sealed block is readable");
      for Column in Column_Id loop
         Expect (Reader.Rows (Doc, Column) = Column_Length (Doc, Column), "rows of a column");
         if Reader.Is_Word (Column) then
            for Row in 0 .. Reader.Rows (Doc, Column) - 1 loop
               Expect (Reader.Word_Cell (Doc, Column, Row) = Cell (Doc, Column, Row), "a word cell");
            end loop;
         end if;
      end loop;
      Expect (Reader.Byte_Cell (Doc, Col_Section_Compressed, 3) = 0, "a byte cell");
      Reader.Check (Doc (0 .. Doc'Last - 1), Valid);
      Expect (not Valid, "a block cut short is not readable");
      Reader.Check (Doc (0 .. 7), Valid);
      Expect (not Valid, "a block without its header is not readable");
   end Reader_Reads_The_Cells;

   procedure Bad_Edits_Are_Refused is
      File   : constant Bytes := Fixture;
      Detail : U64;
   begin
      Expect
        (Emit_Status (File, [(Sec_Rel => 4, Len => 1, Flags => 0)], [9], 1, Emit_Flag_Realign, Detail)
         = No_Section_To_Edit
         and then Detail = 4,
         "no section");
      Expect
        (Emit_Status
           (File,
            [(Sec_Rel => 8, Len => 1, Flags => 0), (Sec_Rel => 8, Len => 1, Flags => 0)],
            [9, 8],
            2,
            Emit_Flag_Realign,
            Detail)
         = Duplicate_Edit
         and then Detail = 8,
         "duplicate edit");
      Expect
        (Emit_Status (File, [(Sec_Rel => 9, Len => 1, Flags => 0)], No_Bytes, 0, 0, Detail)
         = Edit_Payload_Out_Of_Range
         and then Detail = 0,
         "payload out of range");
   end Bad_Edits_Are_Refused;

   procedure Outgrown_Edits_Are_Refused is
      File   : constant Bytes := Fixture;
      Half   : constant := Max_File_Bytes / 2;
      Detail : U64;
   begin
      Expect
        (Emit_Status
           (File,
            [(Sec_Rel => 0, Len => Half, Flags => 0),
             (Sec_Rel => 8, Len => Half, Flags => 0),
             (Sec_Rel => 16, Len => Half, Flags => 0)],
            File,
            3 * Half,
            Emit_Flag_Realign,
            Detail)
         = Too_Large,
         "too large");
   end Outgrown_Edits_Are_Refused;

   procedure Oversized_Loose_Arena_Is_Too_Large is
      type Bytes_Access is access Bytes;
      procedure Release is new Ada.Unchecked_Deallocation (Bytes, Bytes_Access);
      Arena  : Bytes_Access := new Bytes'(0 .. Max_Inflated_Bytes => 0);
      Loose  : constant Loose_Sections (1 .. 0) := [];
      Result : constant Outcome := Parse_Sections (No_Bytes, Arena.all, Loose);
   begin
      Expect (Result.Result = Too_Large and then Result.Block = System.Null_Address, "inflated arena past the limit");
      Release (Arena);
   end Oversized_Loose_Arena_Is_Too_Large;

   procedure Unlocated_Descriptors_Cannot_Move is
      Whole    : constant Bytes := Fixture;
      Info     : constant Offset := Info_At (Whole);
      Entries  : constant Offset := Info + Block_List_Rel + Container.Word_Size;
      L        : constant Container.Info_Layout := Layout_Of (Whole);
      Names_At : constant Offset := L.Descriptors_At + L.Descriptor_Count * Container.Descriptor_Size;
      Detail   : U64;

      procedure Damaged (At_Offset : Offset; Value : Offset) is
         File : constant Bytes := With_Word (Whole, At_Offset, Value);
      begin
         Expect (Layout_Of (File).Descriptor_Count = 0, "no descriptor is located");
         Expect (Emit_Of (File, No_Edits, No_Bytes, Emit_Flag_Realign) = File, "unchanged");
         Expect
           (Emit_Status (File, [(Sec_Rel => 0, Len => 8, Flags => 0)], Repeated (7, 8), 8, 0, Detail)
            = Unaccounted_Move,
            "unaccounted move");
      end Damaged;
   begin
      Expect (L.Descriptor_Count = 4, "every descriptor is located");
      Damaged (Info + Container.Name_Table_Rel_At, Names_At + 1);
      Damaged
        (Entries + Container.Block_Entry_Size + Container.Block_Desc_Rel_At,
         L.Descriptors_At - Block_List_Rel + 3 * Container.Descriptor_Size);
      Damaged (Entries + 2 * Container.Block_Entry_Size + Container.Block_Section_Count_Minus1_At, 1);
      Expect
        (Layout_Of (With_Word (Whole, Entries - Container.Word_Size, 3)).Descriptor_Count = 0,
         "a longer block list locates nothing");
      Expect
        (Layout_Status (With_Word (Whole, Entries - Container.Word_Size, Whole'Length), Detail)
         = Block_Entries_Out_Of_Range,
         "a block list past the info area");
   end Unlocated_Descriptors_Cannot_Move;

   procedure Compressed_Section_Round_Trips is
      Content : constant Bytes := Pattern (2000);
      Corrupt : constant Bytes := [0, 0, 0, 99, 16#78#, 16#9c#, 1, 2, 3, 4];
      File    : constant Bytes :=
        Build_Rsrc
          (Block ("BDEx", Deflated (Content) & Corrupt) & Block ("CONP", To_Vector (Byte_Array'[1, 2, 3, 4, 5], 1)));
      Doc     : constant Bytes := Parsed (File);
      Edited  : Bytes := Content;
   begin
      Expect (Cells (Doc, Col_Section_Compressed) = [1, 0, 0], "compressed flags");
      Expect (Section_Body (Doc, 0) = Content, "inflated body");
      Expect (Arena (Doc, Col_Arena_Inflated) = Content, "inflated arena");
      Expect (Section_Body (Doc, 1) = Corrupt, "a corrupt envelope stays stored");
      Edited (0) := Edited (0) xor 16#ff#;
      declare
         Again : constant Bytes :=
           Parsed
             (Emit_Of
                (File, [(Sec_Rel => 0, Len => 2000, Flags => Edit_Flag_Deflate)], Edited, Emit_Flag_Realign));
      begin
         Expect (Cells (Again, Col_Section_Compressed) = [1, 0, 0], "compressed flags after the edit");
         Expect (Section_Body (Again, 0) = Edited, "edited body");
         Expect (Section_Body (Again, 1) = Corrupt, "the corrupt envelope is kept");
      end;
   end Compressed_Section_Round_Trips;

   procedure Checked_Parse (File : Bytes; Length : Offset) is
      Doc    : constant Outcome := Parse (File, Length);
      Result : Outcome;
   begin
      Expect ((Doc.Block = System.Null_Address) = (Doc.Result /= Ok), "a block comes with success alone");
      if Doc.Result /= Ok then
         return;
      end if;
      declare
         Whole : constant Bytes := Contents (Doc.Block);
      begin
         for Row in 0 .. Column_Length (Whole, Col_Section_Tag) - 1 loop
            Expect (Section_Body (Whole, Row)'Length = Offset (Cell (Whole, Col_Section_Body_Len, Row)), "body");
         end loop;
      end;
      Result := Emit (Doc.Block, No_Edits, No_Bytes, Emit_Flag_Realign);
      Free (Result.Block);
      Free (Doc.Block);
   end Checked_Parse;

   procedure Cut_Or_Damaged_File_Parses_Or_Is_Refused is
      Content : constant Bytes := Pattern (300);
      File    : constant Bytes :=
        Build_Rsrc
          (Block ("BDHb", Content & Deflated (Content))
           & Block ("FPHb", To_Vector (Content, 1))
           & Block ("vers", To_Vector (Byte_Array'[1, 2], 1)));
      Damaged : Bytes := File;
      Flips   : constant Bytes := [16#01#, 16#80#, 16#ff#];
   begin
      Expect (Cells (Parsed (File), Col_Section_Compressed) = [0, 1, 0, 0], "the fixture inflates");
      for Length in Offset range 0 .. File'Length loop
         Checked_Parse (File, Length);
      end loop;
      for At_Offset in Damaged'Range loop
         for Flip of Flips loop
            Damaged (At_Offset) := Damaged (At_Offset) xor Flip;
            Checked_Parse (Damaged, Damaged'Length);
            Damaged (At_Offset) := Damaged (At_Offset) xor Flip;
         end loop;
      end loop;
   end Cut_Or_Damaged_File_Parses_Or_Is_Refused;

   procedure Random_Bytes_Parse_Or_Are_Refused is
      Multiplier : constant U64 := 6364136223846793005;
      Increment  : constant U64 := 1442695040888963407;
      State      : U64 := 4;
      Buffer     : Bytes (0 .. Container.Header_Size + 511) := [others => 0];
      Magic      : constant Bytes := Text ("RSRC" & ASCII.CR & ASCII.LF);
      Length     : Offset;

      function Next return U64 is
      begin
         State := State * Multiplier + Increment;
         return Shift_Right (State, 33);
      end Next;
   begin
      for Round in 1 .. 2000 loop
         Length := Container.Header_Size + Offset (Next mod 512);
         for I in 0 .. Length - 1 loop
            Buffer (I) := U8 (Next mod 256);
         end loop;
         Buffer (0 .. Magic'Length - 1) := Magic;
         Checked_Parse (Buffer, Length);
      end loop;
   end Random_Bytes_Parse_Or_Are_Refused;

   function Aliased_Sections (Tag : Tag_Text; Shared : Bytes; Copies : Positive) return Bytes is
      Items : Section_Vectors.Vector := To_Vector (Shared, 1);
   begin
      for Copy in 2 .. Copies loop
         Items.Append (Byte_Array'[0 => 0]);
      end loop;
      return File : Bytes := Build_Rsrc (Block (Tag, Items) & Block ("vers", To_Vector (Byte_Array'[1, 2], 1))) do
         declare
            Descriptors : constant Offset := Info_At (File) + Layout_Of (File).Descriptors_At;
         begin
            for Copy in 1 .. Offset (Copies) - 1 loop
               Octets.Put_Be32
                 (File, Descriptors + Copy * Container.Descriptor_Size + Container.Descriptor_Sec_Rel_At, 0);
            end loop;
         end;
      end return;
   end Aliased_Sections;

   procedure Too_Many_Descriptors_Are_Refused is
      File    : Bytes := Fixture;
      Entries : constant Offset := Info_At (File) + Block_List_Rel + Container.Word_Size;
      Result  : Outcome;
   begin
      for Index in Offset range 0 .. 2 loop
         Octets.Put_Be32
           (File, Entries + Index * Container.Block_Entry_Size + Container.Block_Section_Count_Minus1_At, U32'Last);
         Octets.Put_Be32 (File, Entries + Index * Container.Block_Entry_Size + Container.Block_Desc_Rel_At, 0);
      end loop;
      Result := Parse (File);
      Expect (Result.Result = Too_Many_Descriptors, "too many descriptors");
      Expect (Result.Detail = U64 (File'Length / Container.Descriptor_Size + 2), "the read that passed the budget");
   end Too_Many_Descriptors_Are_Refused;

   procedure Shared_Envelope_Inflates_Within_Budget is
      Content  : constant Bytes := Pattern (3000);
      Envelope : constant Bytes := Deflated (Content);
      Copies   : constant := 24;
      File     : constant Bytes := Aliased_Sections ("BDEx", Envelope, Copies);
      Doc      : constant Bytes := Parsed (File);
      Inflated : constant Offset := File'Length / Envelope'Length;
   begin
      for Row in Offset range 0 .. Copies - 1 loop
         Expect (Offset (Cell (Doc, Col_Section_Stored_Len, Row)) = Envelope'Length, "every copy is stored whole");
      end loop;
      Expect (Inflated >= 1 and then Inflated < Copies, "the budget cuts the copies short");
      Expect (Column_Length (Doc, Col_Arena_Inflated) = Inflated * Content'Length, "inflated arena length");
      for Row in Offset range 0 .. Copies - 1 loop
         Expect ((Cell (Doc, Col_Section_Compressed, Row) /= 0) = (Row < Inflated), "compressed within the budget");
         Expect (Section_Body (Doc, Row) = (if Row < Inflated then Content else Envelope), "body");
      end loop;
   end Shared_Envelope_Inflates_Within_Budget;

   procedure Loose_Section_Must_Lie_Inside is
      Loose  : constant Loose_Sections :=
        [(Tag        => Tag_Word ("vers"),
          Index      => 0,
          Sec_Rel    => 0,
          Stored_At  => 0,
          Stored_Len => 3,
          Body_At    => 0,
          Body_Len   => 3,
          Compressed => 0)];
      Result : Outcome := Parse_Sections ([1, 2], No_Bytes, Loose);
      Emit_Result : Outcome;
   begin
      Expect (Result.Result = Bad_Section_Span and then Result.Block = System.Null_Address, "bad span");
      Result := Parse_Sections ([1, 2, 3], No_Bytes, Loose);
      Expect (Result.Result = Ok, "loose parse");
      declare
         Doc : constant Bytes := Contents (Result.Block);
      begin
         Expect (Column_Length (Doc, Col_Container_Data_Size) = 0, "no container row");
         Expect (Stored (Doc, 0) = [1, 2, 3], "stored bytes");
      end;
      Emit_Result := Emit (Result.Block, No_Edits, No_Bytes, 0);
      Expect (Emit_Result.Result = No_Container and then Emit_Result.Block = System.Null_Address, "no container");
      Free (Result.Block);
   end Loose_Section_Must_Lie_Inside;

   procedure Loose_Sections_Through_The_Abi is
      Stored_Bytes   : constant Bytes := [1, 2, 3];
      Inflated_Bytes : constant Bytes := [4, 5];
      Loose          : Loose_Sections :=
        [(Tag        => 1,
          Index      => 0,
          Sec_Rel    => 0,
          Stored_At  => 0,
          Stored_Len => 3,
          Body_At    => 0,
          Body_Len   => 3,
          Compressed => 0),
         (Tag        => 2,
          Index      => 1,
          Sec_Rel    => 8,
          Stored_At  => 1,
          Stored_Len => 2,
          Body_At    => 0,
          Body_Len   => 2,
          Compressed => 1)];
      Result         : Outcome := Parse_Sections (Stored_Bytes, Inflated_Bytes, Loose);
   begin
      Expect (Result.Result = Ok, "loose parse");
      declare
         Doc : constant Bytes := Contents (Result.Block);
      begin
         Expect (Cells (Doc, Col_Section_Tag) = [1, 2], "tags");
         Expect (Cells (Doc, Col_Section_Compressed) = [0, 1], "compressed flags");
         Expect (Arena (Doc, Col_Arena_Inflated) = Inflated_Bytes, "inflated arena");
         Expect (Arena (Doc, Col_Arena_File) = Stored_Bytes, "file arena");
         Expect (Section_Body (Doc, 1) = Inflated_Bytes, "body of the compressed section");
      end;
      Free (Result.Block);
      Loose (1).Body_Len := 3;
      Result := Parse_Sections (Stored_Bytes, Inflated_Bytes, Loose);
      Expect (Result.Result = Bad_Section_Span and then Result.Detail = 1, "the row out of range is named");
      Expect (Result.Block = System.Null_Address, "no block on failure");
   end Loose_Sections_Through_The_Abi;

   procedure Document_Through_The_Abi is
      Header : constant Bytes :=
        Text ("RSRC" & ASCII.CR & ASCII.LF)
        & [0, 3]
        & Text ("LVINLBVW")
        & [0, 0, 0, 16#28#, 0, 0, 0, 16#5b#, 0, 0, 0, 16#20#, 0, 0, 0, 8];
      File   : constant Bytes :=
        Header
        & [0, 0, 0, 4, 1, 2, 3, 4]
        & Header
        & Repeated (0, 12)
        & [0, 0, 0, 16#34#, 0, 0, 0, 16#58#, 0, 0, 0, 0]
        & Text ("LVSR")
        & [0, 0, 0, 0, 0, 0, 0, 16#10#]
        & Repeated (0, Container.Descriptor_Size)
        & [2]
        & Text ("hi");
      Doc    : constant Outcome := Parse (File, Flags => Parse_Flag_Heaps);
      Result : Outcome;
   begin
      Expect (Parse (File, Length => 10, Flags => Parse_Flag_Heaps).Result = Too_Small, "too small");
      Expect (Doc.Result = Ok, "parse");
      Expect (Cells (Contents (Doc.Block), Col_Container_Data_Size) = [8], "data size");
      Expect (Cells (Contents (Doc.Block), Col_Section_Stored_Len) = [4], "stored length");
      Expect (Cells (Contents (Doc.Block), Col_Section_Name_Len) = [2], "name length");
      Expect (Arena (Contents (Doc.Block), Col_Arena_File) = File, "file arena");
      Result := Emit (Doc.Block, [(Sec_Rel => 9, Len => 1, Flags => 0)], [Character'Pos ('x')], 0);
      Expect (Result.Result = No_Section_To_Edit and then Result.Detail = 9, "no section to edit");
      Expect (Result.Block = System.Null_Address, "no block on failure");
      Result := Emit (Doc.Block, [(Sec_Rel => 9, Len => 1, Flags => 0)], No_Bytes, 0);
      Expect (Result.Result = Edit_Payload_Out_Of_Range and then Result.Detail = 0, "payload out of range");
      Result := Emit (Doc.Block, No_Edits, No_Bytes, Emit_Flag_Realign);
      Expect (Result.Result = Ok, "emit");
      Expect (Block_Size (Result.Block) = Lw.Document.Size_At + 8 + File'Length, "emitted size");
      Expect (Emitted (Result.Block) = File, "emitted bytes");
      Free (Result.Block);
      Free (System.Null_Address);
      Free (Doc.Block);
   end Document_Through_The_Abi;

   procedure Header_Places_Every_Column is
      Content : constant Bytes := Pattern (300);
      File    : constant Bytes :=
        Build_Rsrc
          (Block ("BDHb", Content & Deflated (Content)) & Block ("vers", To_Vector (Byte_Array'[1, 2], 1)));
      Doc     : constant Bytes := Parsed (File);
      Size    : Offset;
   begin
      Expect (Offset (Octets.Host_U64 (Doc, Document.Size_At)) = Doc'Length, "the block begins with its size");
      for Column in Column_Id loop
         Size :=
           (case Column_Scalar (Column) is
              when Scalar_U8 => 1,
              when Scalar_U16 | Scalar_I16 => Octets.U16_Size,
              when Scalar_U32 | Scalar_I32 => Octets.U32_Size,
              when Scalar_F64 => Octets.U64_Size);
         Expect (Column_At (Doc, Column) mod Size = 0, "aligned " & Column'Image);
         Expect
           (Column_At (Doc, Column) >= Document.Header_Bytes
            and then Column_At (Doc, Column) + Column_Length (Doc, Column) * Size <= Doc'Length,
            "inside the block " & Column'Image);
      end loop;
      Expect (Arena (Doc, Col_Arena_File) = File, "file arena");
      Expect (Arena (Doc, Col_Arena_Inflated) = Content, "inflated arena");
   end Header_Places_Every_Column;

   procedure Envelope_Round_Trips_And_Damage_Is_Refused is
      Content : constant Bytes := Pattern (3000);
      Payload : constant Bytes := Deflated (Content);
      Damaged : Bytes := Payload;
      Short   : Bytes := Payload;
   begin
      Expect (Declared (Payload) = Content'Length, "declared length");
      Expect (Accepts (Payload), "round trip");
      for From_End in Offset range 1 .. Envelope.Checksum_Length loop
         Damaged (Damaged'Last + 1 - From_End) := Damaged (Damaged'Last + 1 - From_End) xor 1;
         Expect (not Accepts (Damaged), "a damaged checksum");
         Damaged (Damaged'Last + 1 - From_End) := Damaged (Damaged'Last + 1 - From_End) xor 1;
      end loop;
      Damaged (Damaged'Length / 2) := Damaged (Damaged'Length / 2) xor 1;
      Expect (not Accepts (Damaged), "a damaged stream");
      for Cut in Offset range 1 .. Envelope.Checksum_Length + 1 loop
         Expect (not Accepts (Payload (0 .. Payload'Last - Cut)), "a cut stream");
      end loop;
      Octets.Put_Be32 (Short, 0, U32 (Content'Length - 1));
      Expect (not Accepts (Short), "a body longer than declared");
      Octets.Put_Be32 (Short, 0, U32 (Content'Length + 1));
      Expect (not Accepts (Short), "a body shorter than declared");
      Expect (Declared ([0, 0, 0, 1, 16#78#]) = None, "too short for an envelope");
      Expect (Declared ([0, 0, 0, 1, 16#78#, 16#9c#, 1, 2, 3]) = None, "too short for a stream");
      Expect (Declared ([0, 0, 0, 1, 16#79#, 16#9c#, 0, 0, 0, 0]) = None, "another method");
      Expect (Declared ([0, 0, 0, 1, 16#78#, 16#9d#, 0, 0, 0, 0]) = None, "a failed header check");
      Expect (Declared ([0, 0, 0, 1, 16#78#, 16#bb#, 0, 0, 0, 0]) = None, "a preset dictionary");
      Expect (Declared ([16#ff#, 0, 0, 0, 16#78#, 16#9c#, 0, 0, 0, 0]) = None, "past the inflated bound");
      Expect (Declared ([0, 16#10#, 0, 0, 16#78#, 16#9c#, 0, 0, 0, 0]) = None, "past the expansion bound");
      Expect (Declared ([0, 0, 0, 1, 16#78#, 16#9c#, 0, 0, 0, 0]) = 1, "the shortest envelope");
   end Envelope_Round_Trips_And_Damage_Is_Refused;

   procedure Checksum_Follows_Stream is
      Payload    : constant Bytes := Deflated (Text ("abcabcabc"));
      Stream_End : constant Offset := Payload'Length - Envelope.Checksum_Length;
      Trailed    : constant Bytes := Payload & Repeated (16#a5#, 5000);
      Displaced  : constant Bytes :=
        Payload (0 .. Stream_End - 1) & Byte_Array'[0 => 0] & Payload (Stream_End .. Payload'Last);
   begin
      Expect (Accepts (Trailed), "bytes after the checksum are ignored");
      Expect (not Accepts (Displaced), "a displaced checksum");
   end Checksum_Follows_Stream;

   procedure Unfinished_Stream_Is_Refused is
      Stream : constant Bytes :=
        [16#00#, 16#00#, 16#00#, 16#18#, 16#78#, 16#9c#, 16#62#, 16#60#, 16#63#, 16#60#, 16#6a#, 16#60#, 16#b8#,
         16#c0#, 16#00#, 16#c4#, 16#8c#, 16#0e#, 16#4c#, 16#0d#, 16#4c#, 16#19#, 16#40#, 16#d6#, 16#07#, 16#86#,
         16#00#, 16#06#, 16#00#, 16#3f#, 16#a1#, 16#05#, 16#96#];
   begin
      Expect (Declared (Stream) = 24, "declared length");
      Expect (not Accepts (Stream), "no final block");
   end Unfinished_Stream_Is_Refused;

   procedure End_Only_Block_Decodes is
      Head     : constant Bytes := [0, 0, 0, 0, 16#78#, 16#9c#];
      End_Only : constant Bytes :=
        [16#05#, 16#c0#, 16#81#, 16#08#, 16#00#, 16#00#, 16#00#, 16#00#, 16#20#, 16#7f#, 16#eb#, 16#03#];
      Empty_Checksum : constant Bytes := [0, 0, 0, 1];
      Unused   : Bytes := End_Only;
   begin
      Expect (Accepts (Head & End_Only & Empty_Checksum), "an empty body is a compressed section");
      Unused (Unused'Last) := 16#0b#;
      Expect (not Accepts (Head & Unused & Empty_Checksum), "the unused code");
      Expect (Accepts (Head & [16#03#, 16#00#] & Empty_Checksum), "an empty fixed block");
      Expect (not Accepts (Head & [16#03#, 16#00#] & [0, 0, 0, 2]), "a wrong checksum of nothing");
   end End_Only_Block_Decodes;

   Minus_One : constant U32 := U32'Last;

   type Tag_List is array (Positive range <>) of Tag_Text;
   Line_Feed : constant Character := ASCII.LF;

   function Label (Doc : Bytes; Row : Offset) return Bytes is
     (Strings_Text
        (Doc, Cell (Doc, Col_Object_Detail_Label_At, Row), Cell (Doc, Col_Object_Detail_Label_Len, Row)));

   procedure Diagram_Heap_Walks is
      R : Byte_Vectors.Vector;
   begin
      Open (R, 16#00a8#, 1);
      Bounds (R, 10, 20, 110, 220);
      Child_Ref (R, 3);
      Open (R, Records.Bd_Class_Primitive, 2);
      Bounds (R, 5, 6, 25, 46);
      Attr16 (R, Records.Raw_Prim_Res_Id, 16#1234#);
      Attr8 (R, Records.Raw_Type_Desc_Index, 7);
      Child_Ref (R, 9);
      Open (R, Records.Class_Text_Label, 3);
      Counted (R, Records.Opcode_Caption, Text ("line" & ASCII.CR & ASCII.LF & "next" & ASCII.CR & "last"));
      Attr32 (R, Records.Raw_Cosm_Color_B, 16#0080_0020#);
      Close (R);
      Close (R);
      Counted (R, Records.Opcode_Size, Repeated (0, 8));
      Child_Ref (R, 2);
      Attr32 (R, Records.Raw_Background_Color, 16#0011_2233#);
      Attr32 (R, Records.Raw_Fg_Color, 16#0100_0000#);
      Close (R);
      declare
         Content : constant Bytes := Heap_Body (R);
         Doc     : constant Bytes := Parse_Heap ("BDHb", Content);
      begin
         Expect (Cells (Doc, Col_Heap_Kind) = [Heap_Kind'Pos (Block_Diagram)], "one diagram heap");
         Expect (Cells (Doc, Col_Heap_Objects_Count) = [3], "objects of the heap");
         Expect (Cells (Doc, Col_Object_Oid) = [1, 2, 3], "oids");
         Expect
           (Cells (Doc, Col_Object_Class_Code)
            = [16#00a8#, U32 (Records.Bd_Class_Primitive), U32 (Records.Class_Text_Label)],
            "classes");
         Expect (Cells (Doc, Col_Object_Parent) = [Minus_One, 0, 1], "parents");
         Expect (Cells (Doc, Col_Object_Payload) = [Minus_One, 0, Minus_One], "payloads");
         Expect (Cells (Doc, Col_Object_Bounds) = [0, 1, Minus_One], "bounds rows");
         Expect (Cells (Doc, Col_Object_Bounds_Abs_Bounds_Top) = [10, 15], "absolute tops");
         Expect (Cells (Doc, Col_Object_Bounds_Abs_Bounds_Left) = [20, 26], "absolute lefts");
         Expect (Cells (Doc, Col_Object_Bounds_Abs_Bounds_Bottom) = [110, 35], "absolute bottoms");
         Expect (Cells (Doc, Col_Object_Bounds_Abs_Bounds_Right) = [220, 66], "absolute rights");
         Expect (Cell (Doc, Col_Object_Offset, 0) = Records.First_Record, "the first object starts the records");
         Expect (Offset (Cell (Doc, Col_Object_End, 0)) = Content'Length, "the first object ends the body");
         Expect (Cell (Doc, Col_Object_Term_Count, 0) = 1, "size records");
         Expect (Cells (Doc, Col_Object_Color) = [0, Minus_One, Minus_One], "colour rows");
         Expect (Cell (Doc, Col_Object_Color_Bg_Rgb, 0) = 16#11_2233#, "background");
         Expect
           (Cell (Doc, Col_Object_Color_Present, 0) = Object_Color_Field_Bg_Rgb, "a transparent colour is absent");
         Expect (Cell (Doc, Col_Object_Type_Desc_Idx, 1) = 7, "type descriptor index");
         Expect (Cell (Doc, Col_Bd_Primitive_Prim_Res_Id, 0) = 16#1234#, "primitive resource");
         Expect (Cells (Doc, Col_Object_Detail) = [Minus_One, Minus_One, 0], "detail rows");
         Expect (Label (Doc, 0) = Text ("line" & Line_Feed & "next" & Line_Feed & "last"), "caption");
         Expect (Cell (Doc, Col_Object_Detail_Label_Mode_Word, 0) = 16#0080_0020#, "label mode word");
         Expect (Cells (Doc, Col_Object_Refs_End) = [2, 3, 3], "reference ends");
         Expect (Cells (Doc, Col_Ref_Owner) = [0, 0, 1], "reference owners");
         Expect (Cells (Doc, Col_Ref_Target) = [3, 2, 9], "reference targets");
         Expect (Cells (Doc, Col_Ref_Kind) = [16#019#, 16#019#, 16#019#], "reference kinds");
      end;
   end Diagram_Heap_Walks;

   procedure Captures_Belong_To_Their_Owner is
      R : Byte_Vectors.Vector;
   begin
      Open (R, Records.Bd_Class_Case_Structure, 1);
      Attr8 (R, Records.Raw_D_Idx, 2);
      Attr8 (R, Records.Raw_Select_Default_Case, 1);
      Group (R, Records.Group_Selector_Range_List);
      Group (R, Records.Group_Entry);
      Attr8 (R, Records.Raw_Selector_Low, 16#fe#);
      Attr16 (R, Records.Raw_Selector_High, 300);
      Attr8 (R, Records.Raw_Selector_Low_Bound, 1);
      Attr8 (R, Records.Raw_Selector_High_Bound, 1);
      Attr8 (R, Records.Raw_Selector_Frame, 1);
      Close (R);
      Close (R);
      Group (R, Records.Group_Selector_String_Pool);
      Counted (R, 0, Text ("alpha"));
      Attr16 (R, 0, 16#0062#);
      Close (R);
      Group (R, Records.Group_Font_Run_List);
      Group (R, Records.Group_Entry);
      Attr8 (R, Records.Raw_Font_Run_Start, 4);
      Attr8 (R, Records.Raw_Font_Run_Font_Id, 2);
      Close (R);
      Close (R);
      Group (R, Records.Group_Font_Run_List);
      Close (R);
      Close (R);
      declare
         Doc : constant Bytes := Parse_Heap ("BDHb", Heap_Body (R));
      begin
         Expect (Cells (Doc, Col_Bd_Frames_D_Idx) = [2], "one frames row");
         Expect (Cell (Doc, Col_Bd_Frames_Default_Frame, 0) = 1, "default frame");
         Expect (Cell (Doc, Col_Bd_Frames_Selector_Ranges_Count, 0) = 1, "selector ranges");
         Expect (Cell (Doc, Col_Selector_Range_Low, 0) = Minus_One - 1, "a signed low end");
         Expect (Cell (Doc, Col_Selector_Range_High, 0) = 300, "high end");
         Expect (Cell (Doc, Col_Selector_Range_Frame, 0) = 1, "frame");
         Expect (Cell (Doc, Col_Bd_Frames_Selector_Strings_Count, 0) = 2, "selector strings");
         Expect
           (Strings_Text
              (Doc, Cell (Doc, Col_Selector_String_Text_At, 0), Cell (Doc, Col_Selector_String_Text_Len, 0))
            = Text ("alpha"),
            "a pooled record");
         Expect
           (Strings_Text
              (Doc, Cell (Doc, Col_Selector_String_Text_At, 1), Cell (Doc, Col_Selector_String_Text_Len, 1))
            = Text ("b"),
            "a pooled scalar");
         Expect (Cell (Doc, Col_Object_Detail_Text_Runs_Count, 0) = 1, "text runs of the owner");
         Expect (Cells (Doc, Col_Text_Run_Start) = [4], "run starts");
         Expect (Cells (Doc, Col_Text_Run_Font_Id) = [2], "run fonts");
      end;
   end Captures_Belong_To_Their_Owner;

   procedure Panel_Heap_Walks is
      R : Byte_Vectors.Vector;
   begin
      Open (R, Records.Fp_Class_Enum_Ring, 1);
      Counted
        (R,
         Records.Opcode_String_Table,
         Byte_Array'[0 => 3] & Text ("One") & Byte_Array'[0, 3] & Text ("Two"));
      Counted (R, Records.Opcode_Description, Text ("  help me " & Line_Feed));
      Counted (R, Records.Opcode_Format_String, Text ("%5.2d"));
      Add
        (R,
         [Records.Lead_Counted_Wide,
          U8 (Records.Raw_Std_Num_Min and 16#ff#),
          8,
          16#40#,
          16#09#,
          16#21#,
          16#fb#,
          16#54#,
          16#44#,
          16#2d#,
          16#18#]);
      Close (R);
      Open (R, Records.Fp_Class_Graph, 2);
      Counted (R, Records.Opcode_Plot_Name, Text ("Plot 0"));
      Attr32 (R, Records.Raw_Plot_Color, 16#00ff_0000#);
      Counted (R, Records.Opcode_Plot_Name, Text ("Plot 1"));
      Close (R);
      Open (R, Records.Fp_Class_Dco, 3);
      Attr8 (R, Records.Raw_Con_Num, 5);
      Attr32 (R, Records.Raw_Short_Text, 16#4142_4344#);
      Attr8 (R, Records.Raw_Format_Style, Character'Pos ('%'));
      Close (R);
      declare
         Doc : constant Bytes := Parse_Heap ("FPHb", Heap_Body (R));
      begin
         Expect (Cells (Doc, Col_Heap_Kind) = [Heap_Kind'Pos (Front_Panel)], "one panel heap");
         Expect (Cells (Doc, Col_Object_Detail) = [0, Minus_One, 1], "detail rows");
         Expect (Cell (Doc, Col_Object_Detail_Items_Count, 0) = 2, "items");
         Expect
           (Strings_Text (Doc, Cell (Doc, Col_Item_Text_At, 0), Cell (Doc, Col_Item_Text_Len, 0)) = Text ("One"),
            "first item");
         Expect
           (Strings_Text (Doc, Cell (Doc, Col_Item_Text_At, 1), Cell (Doc, Col_Item_Text_Len, 1)) = Text ("Two"),
            "second item");
         Expect
           (Strings_Text
              (Doc,
               Cell (Doc, Col_Object_Detail_Help_Text_At, 0),
               Cell (Doc, Col_Object_Detail_Help_Text_Len, 0))
            = Text ("help me"),
            "trimmed help text");
         Expect
           (Cell (Doc, Col_Object_Type_Evidence, 0)
            = Type_Evidence_Enum_Ring + Type_Evidence_Numeric + Type_Evidence_Integer_Format,
            "type evidence");
         Expect (Cell (Doc, Col_Fp_Numeric_Range_Present, 0) = Fp_Numeric_Range_Field_Min, "a minimum alone");
         Expect (Bits (Doc, Col_Fp_Numeric_Range_Min, 0) = 16#4009_21fb_5444_2d18#, "the bits of pi");
         Expect (Cell (Doc, Col_Fp_Graph_Plot_Names_Count, 0) = 2, "plot names");
         Expect (Cell (Doc, Col_Fp_Graph_Plot_Colors_Count, 0) = 1, "plot colours");
         Expect
           (Strings_Text (Doc, Cell (Doc, Col_Plot_Name_Text_At, 1), Cell (Doc, Col_Plot_Name_Text_Len, 1))
            = Text ("Plot 1"),
            "second plot name");
         Expect (Cells (Doc, Col_Plot_Color_Rgb) = [16#ff_0000#], "plot colour");
         Expect (Cell (Doc, Col_Object_Detail_Con_Num, 1) = 5, "connector number");
         Expect (Label (Doc, 1) = Text ("ABCD"), "short text");
         Expect (Cell (Doc, Col_Object_Detail_Present, 1) mod 2 = 0, "a short text is no caption record");
         Expect
           (Strings_Text
              (Doc,
               Cell (Doc, Col_Object_Detail_Display_Format_At, 1),
               Cell (Doc, Col_Object_Detail_Display_Format_Len, 1))
            = Text ("%"),
            "display format");
      end;
   end Panel_Heap_Walks;

   procedure Diagram_Heap_Reads_Its_Payloads is
      R : Byte_Vectors.Vector;
   begin
      Add
        (R,
         [Records.Lead_Open_First,
          Records.Group_Entry,
          Records.Header_Item_Count,
          Records.Type_Tag_Long,
          0,
          U8 (Records.Bd_Class_Array),
          Records.Type_Tag_Oid,
          Records.Wide_Bit,
          0,
          16#00#,
          16#01#,
          16#86#,
          16#a0#]);
      Add
        (R,
         [Records.Lead_Ref,
          Records.Group_Entry,
          Records.Reference_Item_Count,
          Records.Type_Tag_Oid,
          Records.Wide_Bit,
          0,
          16#00#,
          16#01#,
          16#86#,
          16#a1#]);
      Group (R, Records.Group_Array_Index);
      Attr8 (R, Records.Raw_Array_Elem_Value, 7);
      Close (R);
      Attr8 (R, Records.Raw_Array_Elem_Value, 9);
      Close (R);
      Open (R, Records.Bd_Class_Signal, 2);
      Attr16 (R, Records.Raw_Last_Signal_Kind, 16#1234#);
      Add
        (R,
         [Records.Lead_Counted, U8 (Records.Raw_Compressed_Wire_Table and 16#ff#), 3, 16#aa#, 16#bb#, 16#cc#]);
      Add
        (R,
         [Records.Lead_Counted,
          U8 (Records.Raw_Term_Bounds and 16#ff#),
          Records.Rect_Payload_Length,
          16#ff#,
          16#fe#,
          0,
          3,
          0,
          14,
          0,
          19]);
      Attr16 (R, Records.Raw_Term_Bmps, 16#0102#);
      Close (R);
      Open (R, Records.Bd_Class_Case_Structure, 3);
      Attr32 (R, Records.Raw_Struct_Color, 16#00a1_b2c3#);
      Add (R, [Records.Lead_Record, Records.Opcode_Caption, Records.Escaped_Length, 0, 4]);
      Add (R, Text ("wide"));
      Close (R);
      Open (R, Records.Bd_Class_Call_Library, 4);
      Counted
        (R,
         Records.Opcode_Path,
         Text ("PTH0") & Byte_Array'[0, 0, 0, 0, 0, 0, 0, 2, 3] & Text ("lib") & Byte_Array'[0 => 5] & Text ("a.dll"));
      Counted (R, Records.Opcode_Symbol_Name, Text ("entry"));
      Close (R);
      declare
         Content : constant Bytes := Heap_Body (R);
         Doc     : constant Bytes := Parse_Heap ("BDHb", Content);
         Wire_At : constant Offset := Offset (Cell (Doc, Col_Bd_Signal_Wire_Table_At, 0));
         Caption : constant Offset := Offset (Cell (Doc, Col_Object_Detail_Label_Offset, 2));
      begin
         Expect (Cells (Doc, Col_Object_Oid) = [100_000, 2, 3, 4], "a wide oid");
         Expect (Cells (Doc, Col_Ref_Target) = [100_001], "a wide reference");
         Expect (Cells (Doc, Col_Object_Detail) = [0, 1, 2, Minus_One], "detail rows");
         Expect
           (Cell (Doc, Col_Object_Detail_Present, 0) = Object_Detail_Field_Array_Index, "the array index is present");
         Expect (Cell (Doc, Col_Object_Detail_Array_Index, 0) = 7, "the index inside its group");
         Expect (Cell (Doc, Col_Bd_Signal_Last_Signal_Kind, 0) = 16#1234#, "signal kind");
         Expect (Cell (Doc, Col_Bd_Signal_Wire_Table_Len, 0) = 3, "wire table length");
         Expect (Content (Wire_At .. Wire_At + 2) = [16#aa#, 16#bb#, 16#cc#], "wire table bytes");
         Expect (Cell (Doc, Col_Object_Present, 1) = Object_Field_Term_Bounds, "terminal bounds are present");
         Expect (Cell (Doc, Col_Object_Detail_Present, 1) = Object_Detail_Field_Term_Bmp, "terminal bitmap");
         Expect (Cell (Doc, Col_Object_Term_Bounds_Top, 1) = 16#fffe#, "a signed top edge");
         Expect (Cell (Doc, Col_Object_Term_Bounds_Left, 1) = 3, "left edge");
         Expect (Cell (Doc, Col_Object_Term_Bounds_Bottom, 1) = 14, "bottom edge");
         Expect (Cell (Doc, Col_Object_Term_Bounds_Right, 1) = 19, "right edge");
         Expect (Cell (Doc, Col_Object_Detail_Term_Bmp, 1) = 16#0102#, "terminal bitmap value");
         Expect (Cell (Doc, Col_Object_Color_Chrome_Rgb, 0) = 16#a1_b2c3#, "frame colour");
         Expect (Label (Doc, 2) = Text ("wide"), "an escaped caption");
         Expect
           (Cell (Doc, Col_Object_Detail_Label_Length, 2) = Records.Escaped_Header_Length + 4, "caption length");
         Expect
           (Content (Caption + Records.Escaped_Header_Length .. Caption + Records.Escaped_Header_Length + 3)
            = Text ("wide"),
            "caption offset");
         Expect
           (Strings_Text
              (Doc,
               Cell (Doc, Col_Bd_Foreign_Call_Library_Path_At, 0),
               Cell (Doc, Col_Bd_Foreign_Call_Library_Path_Len, 0))
            = Text ("lib/a.dll"),
            "library path");
         Expect
           (Strings_Text
              (Doc,
               Cell (Doc, Col_Bd_Foreign_Call_Entry_Point_At, 0),
               Cell (Doc, Col_Bd_Foreign_Call_Entry_Point_Len, 0))
            = Text ("entry"),
            "entry point");
         Expect
           (Cell (Doc, Col_Object_Type_Evidence, 3) = Type_Evidence_Path + Type_Evidence_Cln_Node, "call evidence");
      end;
   end Diagram_Heap_Reads_Its_Payloads;

   procedure Constant_Keeps_Bytes_And_Text is
      R : Byte_Vectors.Vector;
   begin
      Open (R, Records.Bd_Class_Constant, 1);
      Add (R, [Records.Lead_Counted_Wide, U8 (Records.Raw_Const_Value and 16#ff#), 9, 0, 0, 0, 5]);
      Add (R, Text ("hello"));
      Close (R);
      Open (R, Records.Bd_Class_Constant, 2);
      Add (R, [16#46#, U8 (Records.Raw_Const_Value and 16#ff#), 16#12#, 16#34#]);
      Close (R);
      declare
         Content : constant Bytes := Heap_Body (R);
         Doc     : constant Bytes := Parse_Heap ("BDHb", Content);
         Raw_At  : constant Offset := Offset (Cell (Doc, Col_Bd_Constant_Raw_At, 1));
      begin
         Expect (Cells (Doc, Col_Bd_Constant_Scalar) = [0, 1], "scalar flags");
         Expect
           (Strings_Text (Doc, Cell (Doc, Col_Bd_Constant_Text_At, 0), Cell (Doc, Col_Bd_Constant_Text_Len, 0))
            = Text ("hello"),
            "text");
         Expect (Cell (Doc, Col_Bd_Constant_Raw_Len, 0) = 9, "flat length");
         Expect (Cell (Doc, Col_Bd_Constant_Present, 1) = Bd_Constant_Field_Raw, "a scalar has no text");
         Expect (Cell (Doc, Col_Bd_Constant_Raw_Len, 1) = 2, "scalar length");
         Expect (Content (Raw_At .. Raw_At + 1) = [16#12#, 16#34#], "scalar bytes");
      end;
   end Constant_Keeps_Bytes_And_Text;

   procedure Format_String_Is_A_Number is
      function Integer_Format (Format : String) return Boolean is
        (Texts.Has_Integer_Format (Text (Format), 0, Format'Length));
   begin
      Expect (Integer_Format ("%d"), "decimal");
      Expect (Integer_Format ("%x"), "hexadecimal");
      Expect (Integer_Format ("%#04X"), "padded hexadecimal");
      Expect (not Integer_Format ("%.3f"), "fixed point");
      Expect (not Integer_Format ("%e"), "exponent");
      Expect (not Integer_Format ("abc"), "no conversion");
      Expect (not Integer_Format (""), "empty");
   end Format_String_Is_A_Number;

   procedure Record_Families_Are_Sized is
      function Length (Content : Bytes) return Offset is (Records.Record_Length (Content, 0, Content'Length));
   begin
      Expect (Length ([16#10#, 16#19#, 16#02#, 16#fe#, 0, 16#2f#, 16#fd#, 0, 1]) = 9, "an object header");
      Expect
        (Length ([16#10#, 16#19#, 16#02#, 16#fe#, 0, 16#2f#, 16#fd#, 16#80#, 0, 0, 0, 0, 1]) = 13, "a wide header");
      Expect (Length ([16#10#, 16#25#, 1, 16#fb#, 0, 1]) = 6, "a short list");
      Expect (Length ([16#08#, 16#19#]) = 2, "a close");
      Expect (Length ([16#c4#, 16#22#, 2, 97, 98]) = 5, "a record");
      Expect (Length ([16#c4#, 16#22#, 16#ff#, 1, 2]) = 5 + 16#0102#, "an escaped record");
      Expect (Length ([16#14#, 16#19#, 1, 16#fd#, 0, 1]) = 6, "a reference");
      Expect (Length ([16#14#, 16#19#, 1, 16#fd#, 16#80#, 0, 0, 0, 0, 1]) = 10, "a wide reference");
      Expect (Length ([16#14#, 16#19#, 2, 16#fd#, 0, 1]) = 0, "a reference of two items");
      Expect (Length ([16#24#, 1, 2]) = 3, "a byte attribute");
      Expect (Length ([16#85#, 1, 2, 3, 4, 5]) = 6, "a word attribute");
      Expect (Length ([16#e4#, 1]) = 2, "a flag");
      Expect (Length ([16#02#, 16#fe#]) = 7, "a marker");
      Expect (Length ([16#02#, 16#00#]) = 0, "a marker without its tag");
      Expect (Length ([16#34#, 0]) = 0, "an unknown lead");
      Expect (Length ([0 => 16#c4#]) = 0, "a cut record");
      Expect (Length (No_Bytes) = 0, "nothing");
   end Record_Families_Are_Sized;

   function Heap_Fixture return Bytes is
      R : Byte_Vectors.Vector;
   begin
      Open (R, Records.Bd_Class_Case_Structure, 1);
      Bounds (R, 1, 2, 3, 4);
      Counted (R, Records.Opcode_Caption, Text ("Case"));
      Group (R, Records.Group_Selector_Range_List);
      Group (R, Records.Group_Entry);
      Attr8 (R, Records.Raw_Selector_Low, 1);
      Close (R);
      Close (R);
      Open (R, Records.Bd_Class_Constant, 2);
      Add (R, [Records.Lead_Counted_Wide, U8 (Records.Raw_Const_Value and 16#ff#), 9, 0, 0, 0, 5]);
      Add (R, Text ("hello"));
      Child_Ref (R, 1);
      Close (R);
      Close (R);
      declare
         Content : constant Bytes := Heap_Body (R);
      begin
         return
           Build_Rsrc
             (Block ("BDHb", Content & Deflated (Content))
              & Block ("FPHb", To_Vector (Content, 1))
              & Block ("vers", To_Vector (Byte_Array'[1, 2], 1)));
      end;
   end Heap_Fixture;

   procedure Checked_Walk (File : Bytes; Length : Offset) is
      Doc : constant Outcome := Parse (File, Length, Parse_Flag_Heaps);
   begin
      Expect ((Doc.Block = System.Null_Address) = (Doc.Result /= Ok), "a block comes with success alone");
      if Doc.Result /= Ok then
         return;
      end if;
      declare
         Whole   : constant Bytes := Contents (Doc.Block);
         Objects : constant Offset := Column_Length (Whole, Col_Object_Oid);
         Strings : constant Offset := Column_Length (Whole, Col_Arena_Strings);
         Refs    : U32 := 0;
      begin
         for Row in 0 .. Objects - 1 loop
            Expect
              (Cell (Whole, Col_Object_Parent, Row) = Minus_One
               or else Offset (Cell (Whole, Col_Object_Parent, Row)) < Row,
               "a parent precedes its child");
            Expect (Cell (Whole, Col_Object_Refs_End, Row) >= Refs, "reference ends rise");
            Refs := Cell (Whole, Col_Object_Refs_End, Row);
         end loop;
         Expect (Offset (Refs) = Column_Length (Whole, Col_Ref_Owner), "the objects account for every reference");
         for Row in 0 .. Column_Length (Whole, Col_Object_Detail_Present) - 1 loop
            Expect
              (Offset (Cell (Whole, Col_Object_Detail_Label_At, Row))
               + Offset (Cell (Whole, Col_Object_Detail_Label_Len, Row))
               <= Strings,
               "a label lies in the strings");
         end loop;
      end;
      Free (Doc.Block);
   end Checked_Walk;

   procedure Cut_Or_Damaged_Heaps_Walk_Or_Are_Refused is
      File    : constant Bytes := Heap_Fixture;
      Damaged : Bytes := File;
      Flips   : constant Bytes := [16#01#, 16#80#, 16#ff#];
      Whole   : constant Outcome := Parse (File, Flags => Parse_Flag_Heaps);
   begin
      Expect (Whole.Result = Ok, "the fixture parses");
      Expect (Column_Length (Contents (Whole.Block), Col_Heap_Section) = 3, "three heaps");
      Expect (Column_Length (Contents (Whole.Block), Col_Object_Oid) = 6, "six objects");
      Free (Whole.Block);
      for Length in Offset range 0 .. File'Length loop
         Checked_Walk (File, Length);
      end loop;
      for At_Offset in Damaged'Range loop
         for Flip of Flips loop
            Damaged (At_Offset) := Damaged (At_Offset) xor Flip;
            Checked_Walk (Damaged, Damaged'Length);
            Damaged (At_Offset) := Damaged (At_Offset) xor Flip;
         end loop;
      end loop;
   end Cut_Or_Damaged_Heaps_Walk_Or_Are_Refused;

   procedure Random_Heap_Bodies_Walk is
      Multiplier : constant U64 := 6364136223846793005;
      Increment  : constant U64 := 1442695040888963407;
      State      : U64 := 4;
      Leads      : constant Bytes :=
        [16#c4#,
         16#c5#,
         16#c6#,
         16#ff#,
         16#fd#,
         16#fe#,
         16#fb#,
         16#10#,
         16#11#,
         16#08#,
         16#14#,
         16#00#,
         16#80#,
         16#25#,
         16#19#,
         16#58#,
         16#56#,
         16#24#,
         16#84#];
      Buffer     : Bytes (0 .. 299) := [others => 0];
      Length     : Offset;
      Result     : Outcome;

      function Next return U64 is
      begin
         State := State * Multiplier + Increment;
         return Shift_Right (State, 33);
      end Next;
   begin
      for Round in 1 .. 2000 loop
         Length := Offset (Next mod 300);
         for I in 0 .. Length - 1 loop
            Buffer (I) := (if Next mod 2 = 0 then Leads (Offset (Next mod Leads'Length)) else U8 (Next mod 256));
         end loop;
         for Tag of Tag_List'("BDHb", "FPHb") loop
            Result := Parse_Sections (Buffer (0 .. Length - 1), No_Bytes, Loose_Heap (Tag, Length), Parse_Flag_Heaps);
            Expect (Result.Result = Ok, "a heap body walks");
            Free (Result.Block);
         end loop;
      end loop;
   end Random_Heap_Bodies_Walk;

   procedure Shared_Heap_Body_Walks_Within_Budget is
      R      : Byte_Vectors.Vector;
      Copies : constant := 24;
   begin
      Open (R, Records.Bd_Class_Primitive, 1);
      for Unused in 1 .. 8 loop
         Counted (R, Records.Opcode_Description, Repeated (Character'Pos ('d'), 200));
      end loop;
      Close (R);
      declare
         Content : constant Bytes := Heap_Body (R);
         File    : constant Bytes := Aliased_Sections ("BDHb", Content, Copies);
         Result  : constant Outcome := Parse (File, Flags => Parse_Flag_Heaps);
         Walked  : constant Offset := File'Length / Content'Length;
      begin
         Expect (Result.Result = Ok, "the file parses");
         Expect (Column_Length (Contents (Result.Block), Col_Section_Tag) = Copies + 1, "every copy is a section");
         Expect (Walked >= 1 and then Walked < Copies, "the budget cuts the copies short");
         Expect (Column_Length (Contents (Result.Block), Col_Heap_Section) = Walked, "heaps within the budget");
         Expect (Column_Length (Contents (Result.Block), Col_Object_Oid) = Walked, "objects within the budget");
         Free (Result.Block);
      end;
   end Shared_Heap_Body_Walks_Within_Budget;

   procedure Deep_Nesting_Walks is
      R     : Byte_Vectors.Vector;
      Depth : constant := 500;
   begin
      for Level in 1 .. Depth loop
         Open (R, Records.Bd_Class_Primitive, U16 (Level));
      end loop;
      for Level in 1 .. Depth - 1 loop
         Close (R);
      end loop;
      declare
         Content : constant Bytes := Heap_Body (R);
         Doc     : constant Bytes := Parse_Heap ("BDHb", Content);
      begin
         Expect (Column_Length (Doc, Col_Object_Oid) = Depth, "every level is an object");
         Expect (Column_Length (Doc, Col_Bd_Primitive_Present) = Depth, "every object has its payload");
         for Row in Offset range 0 .. Depth - 1 loop
            Expect (Cell (Doc, Col_Object_Parent, Row) = U32 (Row) - 1, "each level is the child of the one before");
            Expect (Cell (Doc, Col_Object_Payload, Row) = U32 (Row), "payload rows follow the objects");
         end loop;
         Expect (Offset (Cell (Doc, Col_Object_End, 0)) = Content'Length, "an object left open ends the body");
         Expect
           (Offset (Cell (Doc, Col_Object_End, Depth - 1))
            = Records.First_Record + Depth * Records.Header_Length_Narrow + Records.Pair_Length,
            "the innermost object closes first");
      end;
   end Deep_Nesting_Walks;

   procedure Dense_Tables_Walk is
      R     : Byte_Vectors.Vector;
      Table : Byte_Vectors.Vector;
      Count : constant := 120;
   begin
      for Unused in 1 .. Count loop
         Table.Append (1);
         Table.Append (Character'Pos ('x'));
      end loop;
      Open (R, Records.Fp_Class_Enum_Ring, 1);
      Add (R, [Records.Lead_Record, Records.Opcode_String_Table, U8 (Table.Length)]);
      for Value of Table loop
         R.Append (Value);
      end loop;
      Close (R);
      declare
         Doc : constant Bytes := Parse_Heap ("FPHb", Heap_Body (R));
      begin
         Expect (Column_Length (Doc, Col_Item_Text_At) = Count, "every item is a row");
         Expect (Cell (Doc, Col_Object_Detail_Items_Count, 0) = Count, "the object owns every item");
         Expect (Column_Length (Doc, Col_Arena_Strings) = Count, "one byte of text an item");
         for Row in Offset range 0 .. Count - 1 loop
            Expect (Cell (Doc, Col_Item_Text_At, Row) = U32 (Row), "items lie back to back");
         end loop;
      end;
   end Dense_Tables_Walk;

begin
   Run ("a container parses into its header, blocks and sections, and re-emits itself",
        Container_Parses_And_Re_Emits'Access);
   Run ("a name offset with no string of the file at it, or a name table placed inside the subheader, leaves no name",
        Unplaced_Names_Are_Empty'Access);
   Run ("a file that is not a container is refused with what is wrong", Not_A_Container_Is_Refused'Access);
   Run ("an edit moves the sections after it and rebinds their descriptors", Edit_Moves_Sections'Access);
   Run ("the typed reader reads the cells of a sealed block", Reader_Reads_The_Cells'Access);
   Run ("an edit that names no section, or one twice, is refused", Bad_Edits_Are_Refused'Access);
   Run ("edits that outgrow the offsets of a container are refused", Outgrown_Edits_Are_Refused'Access);
   Run ("a section cannot move when the descriptors do not run from the block list to the name table",
        Unlocated_Descriptors_Cannot_Move'Access);
   Run ("a compressed section inflates into the arena and an edit deflates back into an envelope",
        Compressed_Section_Round_Trips'Access);
   Run ("a file cut at every length, or with any byte damaged, parses or is refused",
        Cut_Or_Damaged_File_Parses_Or_Is_Refused'Access);
   Run ("random bytes behind the magic parse or are refused", Random_Bytes_Parse_Or_Are_Refused'Access);
   Run ("a block list that reads more descriptors than the file holds is refused",
        Too_Many_Descriptors_Are_Refused'Access);
   Run ("sections that share one envelope inflate no more of it than the file holds",
        Shared_Envelope_Inflates_Within_Budget'Access);
   Run ("a loose section must lie inside the bytes it names", Loose_Section_Must_Lie_Inside'Access);
   Run ("loose sections become a document through the C ABI, or name the one out of range",
        Loose_Sections_Through_The_Abi'Access);
   Run ("a document is parsed, read, edited and released through the C ABI", Document_Through_The_Abi'Access);
   Run ("the header places every column inside the block, aligned to its scalar",
        Header_Places_Every_Column'Access);
   Run ("an envelope round trips and a damaged one is refused", Envelope_Round_Trips_And_Damage_Is_Refused'Access);
   Run ("the checksum follows the stream and the bytes after it are ignored", Checksum_Follows_Stream'Access);
   Run ("a stream that stops before its final block is refused", Unfinished_Stream_Is_Refused'Access);
   Run ("a block whose only code ends it decodes, and the code it leaves unused is refused",
        End_Only_Block_Decodes'Access);
   Run ("a block diagram heap walks into objects, bounds, labels and grouped references", Diagram_Heap_Walks'Access);
   Run ("font runs, selector ranges and string pools are captured for their owner",
        Captures_Belong_To_Their_Owner'Access);
   Run ("a front panel heap reads items, help text, numeric ranges and plots", Panel_Heap_Walks'Access);
   Run ("a diagram heap reads wide ids, an array index, a signal, terminals, a frame colour and a foreign call",
        Diagram_Heap_Reads_Its_Payloads'Access);
   Run ("a constant keeps the flat bytes and the text of its value", Constant_Keeps_Bytes_And_Text'Access);
   Run ("a format string is a number, an integer by its conversion character", Format_String_Is_A_Number'Access);
   Run ("every record family is sized and an unknown lead stops the walk", Record_Families_Are_Sized'Access);
   Run ("a file of heaps cut at every length, or with any byte damaged, walks or is refused",
        Cut_Or_Damaged_Heaps_Walk_Or_Are_Refused'Access);
   Run ("random heap bodies walk", Random_Heap_Bodies_Walk'Access);
   Run ("heap sections that share one body are walked no further than the file holds",
        Shared_Heap_Body_Walks_Within_Budget'Access);
   Run ("objects nested deeper than the first stack walk into the same rows", Deep_Nesting_Walks'Access);
   Run ("a heap denser than the first estimate of its tables walks into the same rows", Dense_Tables_Walk'Access);
   Run ("loose sections over more inflated bytes than a document holds are too large",
        Oversized_Loose_Arena_Is_Too_Large'Access);
   Ada.Text_IO.Put_Line ("passed" & Passed'Image & " failed" & Failed'Image);
   if Failed /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Lw_Tests;
