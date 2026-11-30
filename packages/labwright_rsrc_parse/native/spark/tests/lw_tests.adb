with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Text_IO;
with System;

with Harness;       use Harness;
with Lw;            use Lw;
with Lw.Container;
with Lw.Document;
with Lw.Envelope;
with Lw.Octets;
with Lw.Tables;     use Lw.Tables;

procedure Lw_Tests is

   use type System.Address;
   use Block_Vectors;
   use Section_Vectors;

   Failed_Expectation : exception;

   Passed : Natural := 0;
   Failed : Natural := 0;

   Block_List_Rel : constant Offset := Container.Min_Name_Offset;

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
      File : constant Bytes := Fixture (False);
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
      Expect (Cell (Doc, Col_Container_Own_Sections, 0) = 4, "own sections");
      Expect (Cells (Doc, Col_Section_Sec_Rel) = [0, 8, 16, 28], "section offsets");
      Expect (Cells (Doc, Col_Section_Index) = [0, 1, 0, 0], "section indexes");
      Expect (Stored (Doc, 2) = Text ("My.lvlib"), "stored bytes");
      Expect (Section_Body (Doc, 3) = [9, 9, 9], "body bytes");
      Expect (Column_Length (Doc, Col_Heap_Section) = 0, "no heap rows");
      Expect (Emit_Of (File, No_Edits, No_Bytes, Emit_Flag_Realign) = File, "re-emits itself");
   end Container_Parses_And_Re_Emits;

   procedure Embedded_Sections_Follow_Own is
      Doc : constant Bytes := Parsed (Fixture (True));
   begin
      Expect (Cell (Doc, Col_Container_Own_Sections, 0) = 3, "own sections");
      Expect
        (Cells (Doc, Col_Section_Tag) = [Tag_Word ("LVSR"), Tag_Word ("LVSR"), Tag_Word ("FTAB"), Tag_Word ("LIBN")],
         "tags");
      Expect
        (Cells (Doc, Col_Section_Space)
         = [Section_Space'Pos (Own), Section_Space'Pos (Own), Section_Space'Pos (Own), Section_Space'Pos (Embedded)],
         "spaces");
   end Embedded_Sections_Follow_Own;

   procedure Not_A_Container_Is_Refused is
      File     : constant Bytes := Fixture (False);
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
      File      : constant Bytes := Fixture (False);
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
      Expect (Container.Final_Entry_Sec_Rel (Grown, Layout_Of (Grown)) = 32, "final entry rebinds");
      Expect (Cells (Realigned, Col_Section_Sec_Rel) = [0, 8, 16, 28], "realigned offsets");
      Expect
        (Shrunk (Container.Header_Size .. Container.Header_Size + 7) = [0, 0, 0, 1, 7, 0, 0, 0], "padding is zero");
      Expect (Same = File, "an edit of equal bytes changes nothing");
   end Edit_Moves_Sections;

   procedure Bad_Edits_Are_Refused is
      File   : constant Bytes := Fixture (False);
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
      File   : constant Bytes := Fixture (False);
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

   procedure Unaccounted_Section_Cannot_Move is
      File            : Bytes := Fixture (False);
      Info            : constant Offset := Info_At (File);
      L               : constant Container.Info_Layout := Layout_Of (File);
      Final_Entry     : constant Offset :=
        Info + Block_List_Rel + Container.Word_Size + 2 * Container.Block_Entry_Size;
      Libn_Descriptor : constant Offset := L.Descriptors_At + 2 * Container.Descriptor_Size;
      Detail          : U64;
   begin
      Octets.Put_Be32
        (File,
         Final_Entry + Container.Block_Desc_Rel_At,
         U32 (Libn_Descriptor + 8 - (Block_List_Rel + Container.Descriptors_After_Block_List)));
      Octets.Put_Be32 (File, Info + Libn_Descriptor + 12, 28);
      Expect (Container.Final_Entry_Sec_Rel (File, Layout_Of (File)) = None, "no final entry");
      Expect (Emit_Of (File, No_Edits, No_Bytes, Emit_Flag_Realign) = File, "unchanged");
      Expect
        (Emit_Status (File, [(Sec_Rel => 0, Len => 8, Flags => 0)], Repeated (7, 8), 8, 0, Detail) = Unaccounted_Move,
         "unaccounted move");
   end Unaccounted_Section_Cannot_Move;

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
      File    : Bytes := Fixture (False);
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
      File   : constant Bytes :=
        Text ("RSRC" & ASCII.CR & ASCII.LF)
        & [0, 3]
        & Text ("LVINLBVW")
        & [0, 0, 0, 16#24#, 0, 0, 0, 16#3f#, 0, 0, 0, 16#20#, 0, 0, 0, 4, 1, 2, 3, 4]
        & Text ("RSRC" & ASCII.CR & ASCII.LF)
        & [0, 3]
        & Text ("LVINLBVW")
        & [0, 0, 0, 16#24#, 0, 0, 0, 16#3f#, 0, 0, 0, 16#20#, 0, 0, 0, 4]
        & Repeated (0, 12)
        & [0, 0, 0, 16#34#, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2]
        & Text ("hi");
      Doc    : constant Outcome := Parse (File, Flags => Parse_Flag_Heaps);
      Result : Outcome;
   begin
      Expect (Parse (File, Length => 10, Flags => Parse_Flag_Heaps).Result = Too_Small, "too small");
      Expect (Doc.Result = Ok, "parse");
      Expect (Cells (Contents (Doc.Block), Col_Container_Data_Size) = [4], "data size");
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

   procedure Trailing_Pascal_Start_Finds_The_Name is
   begin
      Expect (Octets.Trailing_Pascal_Start ([0, 1, 2, 3, 2, 97, 98], 0, 7) = 4, "a trailing name");
      Expect (Octets.Trailing_Pascal_Start ([5, 16#ff#, 16#fe#, 0], 0, 4) = None, "no printable name");
      Expect (Octets.Trailing_Pascal_Start (No_Bytes, 0, 0) = None, "nothing");
      Expect (Octets.Trailing_Pascal_Start ([0 => 1], 0, 1) = None, "a lone byte");
   end Trailing_Pascal_Start_Finds_The_Name;

begin
   Run ("a container parses into its header, blocks and sections, and re-emits itself",
        Container_Parses_And_Re_Emits'Access);
   Run ("embedded sections follow the own ones", Embedded_Sections_Follow_Own'Access);
   Run ("a file that is not a container is refused with what is wrong", Not_A_Container_Is_Refused'Access);
   Run ("an edit moves the sections after it and rebinds their descriptors", Edit_Moves_Sections'Access);
   Run ("an edit that names no section, or one twice, is refused", Bad_Edits_Are_Refused'Access);
   Run ("edits that outgrow the offsets of a container are refused", Outgrown_Edits_Are_Refused'Access);
   Run ("a section no descriptor accounts for cannot move", Unaccounted_Section_Cannot_Move'Access);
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
   Run ("the start of a trailing Pascal string is found", Trailing_Pascal_Start_Finds_The_Name'Access);
   Ada.Text_IO.Put_Line ("passed" & Passed'Image & " failed" & Failed'Image);
   if Failed /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Lw_Tests;
