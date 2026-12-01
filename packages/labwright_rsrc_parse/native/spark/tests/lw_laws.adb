with Ada.Command_Line;
with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Ordered_Sets;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Text_IO;
with System;

with Checks;
with Corpus;
with Harness;       use Harness;
with Lw;            use Lw;
with Lw.Container;
with Lw.Octets;
with Lw.Records;
with Lw.Tables;     use Lw.Tables;

procedure Lw_Laws is

   use type System.Address;
   use type Corpus.Bytes_Access;

   Broken : exception;

   Sign_Bit : constant U32 := 2 ** 31;
   Word_Span : constant := 2 ** 32;
   Grown_By : constant := 5;
   Tag_Length : constant := 4;
   Name_Key : constant String := """name"":""";
   Front_Panel_Key : constant String := """fp"":";
   Block_Diagram_Key : constant String := """bd"":";
   Blocks_Key : constant String := """blocks"": [";
   Error_Key : constant String := """error"":";
   Quote : constant Character := '"';
   Escape : constant Character := '\';

   type Snapshot (Blocks_Length : Natural) is record
      Decodes       : Boolean;
      Front_Panel   : Offset;
      Block_Diagram : Offset;
      Blocks        : String (1 .. Blocks_Length);
   end record;

   package Snapshot_Maps is new Ada.Containers.Indefinite_Hashed_Maps (String, Snapshot, Ada.Strings.Hash, "=");
   package Tag_Sets is new Ada.Containers.Indefinite_Ordered_Sets (String);

   type Color_Bit is (Background, Foreground, Content, Chrome);
   type Census is array (Color_Bit) of Natural;

   Color_Flag : constant array (Color_Bit) of U8 :=
     [Background => Object_Color_Field_Bg_Rgb,
      Foreground => Object_Color_Field_Fg_Rgb,
      Content    => Object_Color_Field_Content_Rgb,
      Chrome     => Object_Color_Field_Chrome_Rgb];
   Color_Column : constant array (Color_Bit) of Column_Id :=
     [Background => Col_Object_Color_Bg_Rgb,
      Foreground => Col_Object_Color_Fg_Rgb,
      Content    => Col_Object_Color_Content_Rgb,
      Chrome     => Col_Object_Color_Chrome_Rgb];

   Snapshots     : Snapshot_Maps.Map;
   Files         : Natural := 0;
   Parsed        : Natural := 0;
   Refused       : Natural := 0;
   Non_Canonical : Natural := 0;
   Edits_Applied : Natural := 0;
   Stale_Descriptors : Natural := 0;
   Stale_Files   : Natural := 0;
   Edit_Refused  : Natural := 0;
   Snapshotted   : Natural := 0;
   Objects       : Natural := 0;
   Color_Rows    : Natural := 0;
   Plot_Colors   : Natural := 0;
   Colors        : Census := [others => 0];

   procedure Law (Holds : Boolean; Name : String) is
   begin
      if not Holds then
         raise Broken with Name;
      end if;
   end Law;

   function Signed (Value : U32) return I64 is (if Value >= Sign_Bit then I64 (Value) - Word_Span else I64 (Value));

   function Rows (Doc : Bytes; Column : Column_Id) return Offset renames Column_Length;

   function Value (Doc : Bytes; Column : Column_Id; Row : Offset) return Offset is (Offset (Cell (Doc, Column, Row)));

   function Tag_Text_Of (Word : U32) return String is
      Result : String (1 .. Tag_Length);
      Rest   : U32 := Word;
   begin
      for I in reverse Result'Range loop
         Result (I) := Character'Val (Rest mod 2 ** U8_Bits);
         Rest := Rest / 2 ** U8_Bits;
      end loop;
      return Result;
   end Tag_Text_Of;

   function Joined (Tags : Tag_Sets.Set) return String is
      Result : String (1 .. Natural (Tags.Length) * (Tag_Length + 1));
      Last   : Natural := 0;
   begin
      for Tag of Tags loop
         Result (Last + 1 .. Last + Tag_Length) := Tag;
         Result (Last + Tag_Length + 1) := ',';
         Last := Last + Tag_Length + 1;
      end loop;
      return Result;
   end Joined;

   function Quoted (Line : String; From : Positive) return String is
      Result : String (1 .. Line'Length);
      Last   : Natural := 0;
      I      : Positive := From;
   begin
      while I <= Line'Last and then Line (I) /= Quote loop
         if Line (I) = Escape and then I < Line'Last then
            I := I + 1;
         end if;
         Last := Last + 1;
         Result (Last) := Line (I);
         I := I + 1;
      end loop;
      return Result (1 .. Last);
   end Quoted;

   function Number (Line : String; From : Positive) return Offset is
      Result : Offset := 0;
      I      : Positive := From;
   begin
      while I <= Line'Last and then Line (I) in '0' .. '9' loop
         Result := Result * 10 + Character'Pos (Line (I)) - Character'Pos ('0');
         I := I + 1;
      end loop;
      return Result;
   end Number;

   procedure Load_Snapshots (Path : String) is
      use Ada.Strings.Fixed;
      Source  : Ada.Text_IO.File_Type;
      Current : Tag_Sets.Set;
   begin
      Ada.Text_IO.Open (Source, Ada.Text_IO.In_File, Path);
      while not Ada.Text_IO.End_Of_File (Source) loop
         declare
            Line   : constant String := Ada.Text_IO.Get_Line (Source);
            Blocks : constant Natural := Index (Line, Blocks_Key);
            Name   : constant Natural := Index (Line, Name_Key);
            Front  : constant Natural := Index (Line, Front_Panel_Key);
            Back   : constant Natural := Index (Line, Block_Diagram_Key);
            At_Tag : Natural;
         begin
            if Blocks /= 0 then
               Current.Clear;
               At_Tag := Index (Line, [Quote], Blocks + Blocks_Key'Length);
               while At_Tag /= 0 loop
                  Current.Include (Quoted (Line, At_Tag + 1));
                  At_Tag := Index (Line, [Quote], At_Tag + 1);
                  exit when At_Tag = 0 or else At_Tag = Line'Last;
                  At_Tag := Index (Line, [Quote], At_Tag + 1);
               end loop;
            elsif Name /= 0 and then Index (Line, Error_Key) /= 0 then
               Snapshots.Include
                 (Quoted (Line, Name + Name_Key'Length),
                  (Blocks_Length => 0, Decodes => False, Front_Panel => 0, Block_Diagram => 0, Blocks => ""));
            elsif Name /= 0 and then Front /= 0 and then Back /= 0 then
               declare
                  Blocks_Text : constant String := Joined (Current);
               begin
                  Snapshots.Include
                    (Quoted (Line, Name + Name_Key'Length),
                     (Blocks_Length => Blocks_Text'Length,
                      Decodes       => True,
                      Front_Panel   => Number (Line, Front + Front_Panel_Key'Length),
                      Block_Diagram => Number (Line, Back + Block_Diagram_Key'Length),
                      Blocks        => Blocks_Text));
               end;
            end if;
         end;
      end loop;
      Ada.Text_IO.Close (Source);
   end Load_Snapshots;

   procedure Container_Laws (File : Bytes; Doc : Bytes) is
      Info_At   : constant Offset := Value (Doc, Col_Container_Info_Offset, 0);
      Data_At   : constant Offset := Value (Doc, Col_Container_Data_Offset, 0);
      Own       : constant Offset := Value (Doc, Col_Container_Own_Sections, 0);
      Sections  : constant Offset := Rows (Doc, Col_Section_Tag);
      Stored_At : Offset;
   begin
      Law (Arena (Doc, Col_Arena_File) = File, "the file arena is the file");
      Law (Rows (Doc, Col_Container_Info_Offset) = 1, "a parsed file has one container row");
      Law (Data_At >= Container.Header_Size and then Data_At <= Info_At and then Info_At <= File'Length,
           "the header, the data area and the info area follow one another inside the file");
      Law (Info_At = Octets.Word (File, Container.Info_Offset_At), "the info offset is the header's");
      Law (Value (Doc, Col_Container_Name_At, 0) + Value (Doc, Col_Container_Name_Len, 0) <= File'Length,
           "the name lies inside the file");
      Law (Own <= Sections, "the own sections are sections");
      for Row in 0 .. Sections - 1 loop
         Stored_At := Value (Doc, Col_Section_Stored_At, Row);
         Law ((Cell (Doc, Col_Section_Space, Row) = Section_Space'Pos (Tables.Own)) = (Row < Own),
              "the own sections come first");
         Law (Stored_At + Value (Doc, Col_Section_Stored_Len, Row) <= File'Length,
              "a stored span lies inside the file");
         if Row < Own then
            Law (Stored_At = Data_At + Value (Doc, Col_Section_Sec_Rel, Row) + Container.Word_Size,
                 "an own section is stored after its length word in the data area");
            Law (Octets.Word (File, Stored_At - Container.Word_Size) = Value (Doc, Col_Section_Stored_Len, Row),
                 "an own section is as long as its length word says");
         end if;
         if Cell (Doc, Col_Section_Compressed, Row) = 0 then
            Law (Value (Doc, Col_Section_Body_At, Row) = Stored_At
                 and then Cell (Doc, Col_Section_Body_Len, Row) = Cell (Doc, Col_Section_Stored_Len, Row),
                 "a section that is not compressed is its stored bytes");
         end if;
      end loop;
   end Container_Laws;

   procedure Heap_Laws (Doc : Bytes) is
      First    : Offset;
      Count    : Offset;
      Length   : Offset;
      Parent   : I64;
      Refs     : Offset := 0;
      Next_Row : Offset := 0;
   begin
      for Heap in 0 .. Rows (Doc, Col_Heap_Section) - 1 loop
         First := Value (Doc, Col_Heap_Objects_First, Heap);
         Count := Value (Doc, Col_Heap_Objects_Count, Heap);
         Length := Value (Doc, Col_Section_Body_Len, Value (Doc, Col_Heap_Section, Heap));
         Law (First = Next_Row, "the heaps tile the objects");
         Next_Row := First + Count;
         for Row in First .. First + Count - 1 loop
            Law (Value (Doc, Col_Object_Offset, Row) >= Records.First_Record
                 and then Value (Doc, Col_Object_Offset, Row) < Value (Doc, Col_Object_End, Row)
                 and then Value (Doc, Col_Object_End, Row) <= Length,
                 "an object's span lies inside its heap body");
            Law (Row = First or else Value (Doc, Col_Object_Offset, Row - 1) < Value (Doc, Col_Object_Offset, Row),
                 "objects are in the order of their headers");
            Parent := Signed (Cell (Doc, Col_Object_Parent, Row));
            Law (Parent = None or else (Parent >= First and then Parent < Row), "a parent precedes its child in its heap");
            if Parent /= None then
               Law (Value (Doc, Col_Object_Offset, Parent) < Value (Doc, Col_Object_Offset, Row)
                    and then Value (Doc, Col_Object_End, Row) <= Value (Doc, Col_Object_End, Parent),
                    "a child's span nests inside its parent's");
            end if;
         end loop;
      end loop;
      Law (Next_Row = Rows (Doc, Col_Object_Oid), "the heaps account for every object");
      for Row in 0 .. Rows (Doc, Col_Object_Oid) - 1 loop
         for Ref in Refs .. Value (Doc, Col_Object_Refs_End, Row) - 1 loop
            Law (Value (Doc, Col_Ref_Owner, Ref) = Row, "an object's references name it as their owner");
         end loop;
         Law (Value (Doc, Col_Object_Refs_End, Row) >= Refs, "reference ranges follow one another");
         Refs := Value (Doc, Col_Object_Refs_End, Row);
      end loop;
      Law (Refs = Rows (Doc, Col_Ref_Owner), "the objects account for every reference");
   end Heap_Laws;

   procedure Color_Laws (Doc : Bytes) is
      Present : U8;
   begin
      Objects := Objects + Natural (Rows (Doc, Col_Object_Oid));
      Color_Rows := Color_Rows + Natural (Rows (Doc, Col_Object_Color_Present));
      Plot_Colors := Plot_Colors + Natural (Rows (Doc, Col_Plot_Color_Rgb));
      for Row in 0 .. Rows (Doc, Col_Object_Color_Present) - 1 loop
         Present := U8 (Cell (Doc, Col_Object_Color_Present, Row));
         Law (Present /= 0, "a colour row carries a colour");
         for Bit in Color_Bit loop
            if (Present and Color_Flag (Bit)) /= 0 then
               Colors (Bit) := Colors (Bit) + 1;
               Law (Cell (Doc, Color_Column (Bit), Row) <= Records.Rgb_Mask, "a colour is 24 bits");
            end if;
         end loop;
      end loop;
      for Row in 0 .. Rows (Doc, Col_Plot_Color_Rgb) - 1 loop
         Law (Cell (Doc, Col_Plot_Color_Rgb, Row) <= Records.Rgb_Mask, "a plot colour is 24 bits");
         Law (Value (Doc, Col_Plot_Color_Owner, Row) < Rows (Doc, Col_Fp_Graph_Plot_Colors_First),
              "a plot colour belongs to a graph");
      end loop;
   end Color_Laws;

   procedure Snapshot_Laws (Key : String; Doc : Bytes) is
      Tags          : Tag_Sets.Set;
      Front_Panel   : Offset := 0;
      Block_Diagram : Offset := 0;
   begin
      if not Snapshots.Contains (Key) or else not Snapshots (Key).Decodes then
         return;
      end if;
      for Row in 0 .. Rows (Doc, Col_Block_Tag) - 1 loop
         Tags.Include (Tag_Text_Of (Cell (Doc, Col_Block_Tag, Row)));
      end loop;
      for Heap in 0 .. Rows (Doc, Col_Heap_Kind) - 1 loop
         if Cell (Doc, Col_Heap_Kind, Heap) = Heap_Kind'Pos (Tables.Front_Panel) then
            Front_Panel := Front_Panel + Value (Doc, Col_Heap_Objects_Count, Heap);
         else
            Block_Diagram := Block_Diagram + Value (Doc, Col_Heap_Objects_Count, Heap);
         end if;
      end loop;
      Law (Joined (Tags) = Snapshots (Key).Blocks, "the block set is the snapshot's");
      Law (Front_Panel = Snapshots (Key).Front_Panel, "the front panel objects are as many as the snapshot's");
      Law (Block_Diagram = Snapshots (Key).Block_Diagram, "the block diagram objects are as many as the snapshot's");
      Snapshotted := Snapshotted + 1;
   end Snapshot_Laws;

   function Emit_Bytes
     (Doc : System.Address; Edits : Tables.Edits; Payloads : Bytes; Flags : U32; Result : out Status) return Bytes
   is
      Outcome : constant Harness.Outcome := Emit (Doc, Edits, Payloads, Flags);
   begin
      Result := Outcome.Result;
      if Outcome.Result /= Ok then
         Law (Outcome.Block = System.Null_Address, "a refused emit returns no block");
         return No_Bytes;
      end if;
      return Written : constant Bytes := Emitted (Outcome.Block) do
         Free (Outcome.Block);
      end return;
   end Emit_Bytes;

   function Described_Span (File : Bytes; L : Container.Info_Layout; Descriptor : Offset) return Bytes is
      Sec_Rel : constant Offset :=
        Octets.Word
          (File,
           L.Info_At + L.Descriptors_At + Descriptor * Container.Descriptor_Size + Container.Descriptor_Sec_Rel_At);
      Data_At : constant Offset := L.Data_Offset + Sec_Rel;
   begin
      if Data_At > L.Info_At - Container.Word_Size
        or else Octets.Word (File, Data_At) > L.Info_At - Container.Word_Size - Data_At
      then
         return No_Bytes;
      end if;
      return Span : constant Bytes (0 .. Octets.Word (File, Data_At) - 1) :=
        File (Data_At + Container.Word_Size .. Data_At + Container.Word_Size + Octets.Word (File, Data_At) - 1);
   end Described_Span;

   procedure Count_Stale_Descriptors (File : Bytes; Moved : Bytes; Edited_Sec_Rel : U32) is
      Before : Container.Info_Layout;
      After  : Container.Info_Layout;
      Result : Status;
      Detail : U64;
      Stale  : Boolean := False;
   begin
      Container.Read_Info_Layout (File, Before, Result, Detail);
      Law (Result = Ok, "a file that emits has an info layout");
      Container.Read_Info_Layout (Moved, After, Result, Detail);
      Law (Result = Ok, "an edited file has an info layout");
      Law (After.Descriptor_Count = Before.Descriptor_Count and then After.Descriptors_At = Before.Descriptors_At,
           "an edit keeps the descriptors where they were in the info area");
      for Descriptor in 0 .. Before.Descriptor_Count - 1 loop
         declare
            Descriptor_At : constant Offset :=
              Before.Info_At + Before.Descriptors_At + Descriptor * Container.Descriptor_Size;
            Space         : constant U32 := Octets.Be32 (File, Descriptor_At + Container.Descriptor_Space_At);
            Kept          : constant Boolean :=
              Octets.Be32 (File, Descriptor_At + Container.Descriptor_Sec_Rel_At) = Edited_Sec_Rel
              or else Described_Span (Moved, After, Descriptor) = Described_Span (File, Before, Descriptor);
         begin
            if Space in Container.Own_Space_Word | Container.Embedded_Space_Word then
               Law (Kept, "a descriptor of the own or the embedded space names the same bytes after an edit");
            elsif not Kept then
               Stale_Descriptors := Stale_Descriptors + 1;
               Stale := True;
            end if;
         end;
      end loop;
      if Stale then
         Stale_Files := Stale_Files + 1;
      end if;
   end Count_Stale_Descriptors;

   procedure Edit_Laws
     (File : Bytes; Block : System.Address; Doc : Bytes; Edited : Offset; Payload : Bytes; Flags : U32)
   is
      Sec_Rel : constant U32 := Cell (Doc, Col_Section_Sec_Rel, Edited);
      Result  : Status;
      Moved   : constant Bytes :=
        Emit_Bytes (Block, [(Sec_Rel => Sec_Rel, Len => U32 (Payload'Length), Flags => 0)], Payload, Flags, Result);
      Again   : Outcome;
   begin
      if Result /= Ok then
         Law (Result in Unaccounted_Move | Too_Large, "an edit is applied or its move is unaccounted");
         Edit_Refused := Edit_Refused + 1;
         return;
      end if;
      Edits_Applied := Edits_Applied + 1;
      if Flags = 0 then
         Law (Moved'Length = File'Length + Payload'Length - Value (Doc, Col_Section_Stored_Len, Edited),
              "an edit without realignment changes the length of the file by what it adds");
      end if;
      Count_Stale_Descriptors (File, Moved, Sec_Rel);
      Again := Parse (Moved, Flags => Parse_Flag_Heaps);
      Law (Again.Result = Ok, "an edited file parses");
      declare
         After : constant Bytes (0 .. Block_Size (Again.Block) - 1) with Import, Address => Again.Block;
         Round : constant Bytes := Emit_Bytes (Again.Block, No_Edits, No_Bytes, 0, Result);
      begin
         Law (Result = Ok and then Round = Moved, "an edited file re-emits as itself");
         Law (Value (After, Col_Container_Own_Sections, 0) = Value (Doc, Col_Container_Own_Sections, 0),
              "an edit keeps every own section");
         Law (Rows (After, Col_Section_Tag) = Rows (Doc, Col_Section_Tag),
              "an edit keeps every section of both spaces");
         for Row in 0 .. Rows (Doc, Col_Section_Tag) - 1 loop
            Law (Cell (After, Col_Section_Tag, Row) = Cell (Doc, Col_Section_Tag, Row)
                 and then Cell (After, Col_Section_Index, Row) = Cell (Doc, Col_Section_Index, Row)
                 and then Cell (After, Col_Section_Space, Row) = Cell (Doc, Col_Section_Space, Row),
                 "an edit keeps the order of the sections");
            if Cell (Doc, Col_Section_Sec_Rel, Row) = Sec_Rel then
               Law (Stored (After, Row) = Payload, "the edited section holds the payload");
            else
               Law (Stored (After, Row) = Stored (Doc, Row), "an edit leaves the other sections' bytes alone");
            end if;
         end loop;
      end;
      Free (Again.Block);
   end Edit_Laws;

   procedure Emit_Laws (File : Bytes; Block : System.Address; Doc : Bytes) is
      Canonical : constant Boolean :=
        Octets.Word (File, Container.Data_Size_At)
        = Value (Doc, Col_Container_Info_Offset, 0) - Value (Doc, Col_Container_Data_Offset, 0);
      Result    : Status;
      Same      : constant Bytes := Emit_Bytes (Block, No_Edits, No_Bytes, 0, Result);
   begin
      Law (Result = Ok, "a document with a container emits");
      Law (Same'Length = File'Length, "an emit without edits is as long as the file");
      if Canonical then
         Law (Same = File, "an emit without edits is the file");
      else
         Non_Canonical := Non_Canonical + 1;
         for I in File'Range loop
            Law (I in Container.Data_Size_At .. Container.Data_Size_At + Container.Word_Size - 1
                 or else Same (I) = File (I),
                 "an emit without edits differs from the file in its data size word alone");
         end loop;
         Law (Octets.Word (Same, Container.Data_Size_At)
              = Value (Doc, Col_Container_Info_Offset, 0) - Value (Doc, Col_Container_Data_Offset, 0),
              "an emit writes the data size the areas imply");
      end if;
      Law (Emit_Bytes (Block, No_Edits, No_Bytes, Emit_Flag_Realign, Result) = Same and then Result = Ok,
           "an emit without edits is the same with and without realignment");
      if Value (Doc, Col_Container_Own_Sections, 0) = 0 then
         return;
      end if;
      declare
         Own    : constant Offset := Value (Doc, Col_Container_Own_Sections, 0);
         Lowest : Offset := 0;
      begin
         for Row in 1 .. Own - 1 loop
            if Cell (Doc, Col_Section_Sec_Rel, Row) < Cell (Doc, Col_Section_Sec_Rel, Lowest) then
               Lowest := Row;
            end if;
         end loop;
         declare
            Before : constant Bytes := Stored (Doc, Lowest);
            Grown  : constant Bytes (0 .. Before'Length + Grown_By - 1) := Before & [0 .. Grown_By - 1 => 0];
            Halved : constant Bytes (0 .. Before'Length / 2 - 1) := Before (0 .. Before'Length / 2 - 1);
            Kept   : constant Bytes :=
              Emit_Bytes
                (Block,
                 [(Sec_Rel => Cell (Doc, Col_Section_Sec_Rel, Lowest), Len => U32 (Before'Length), Flags => 0)],
                 Before,
                 0,
                 Result);
         begin
            Law (Result = Ok and then Kept = Same, "an edit that writes a section's own bytes changes nothing");
            Edit_Laws (File, Block, Doc, Lowest, Grown, 0);
            Edit_Laws (File, Block, Doc, Lowest, Grown, Emit_Flag_Realign);
            Edit_Laws (File, Block, Doc, Lowest, Halved, Emit_Flag_Realign);
         end;
         for Row in Own .. Rows (Doc, Col_Section_Tag) - 1 loop
            declare
               Before : constant Bytes := Stored (Doc, Row);
               Grown  : constant Bytes (0 .. Before'Length + Grown_By - 1) := Before & [0 .. Grown_By - 1 => 0];
            begin
               Edit_Laws (File, Block, Doc, Row, Grown, 0);
            end;
         end loop;
      end;
   end Emit_Laws;

   procedure Check_File (Path : String; Key : String) is
      File    : Corpus.Bytes_Access := Corpus.Read_Vi (Path);
      Outcome : constant Harness.Outcome := Parse (File.all, Flags => Parse_Flag_Heaps);
   begin
      Files := Files + 1;
      if Outcome.Result /= Ok then
         Law (Outcome.Block = System.Null_Address, "a refused parse returns no block");
         Law (not Snapshots.Contains (Key) or else not Snapshots (Key).Decodes,
              "a file the snapshot decodes is parsed");
         Refused := Refused + 1;
         Corpus.Free (File);
         return;
      end if;
      Parsed := Parsed + 1;
      declare
         Doc : constant Bytes (0 .. Block_Size (Outcome.Block) - 1) with Import, Address => Outcome.Block;
      begin
         Checks.Check_Doc (Doc);
         Container_Laws (File.all, Doc);
         Heap_Laws (Doc);
         Color_Laws (Doc);
         Snapshot_Laws (Key, Doc);
         Emit_Laws (File.all, Outcome.Block, Doc);
      end;
      Free (Outcome.Block);
      Corpus.Free (File);
   exception
      when Error : others =>
         Ada.Text_IO.Put_Line (Key & ": " & Ada.Exceptions.Exception_Message (Error));
         raise;
   end Check_File;

begin
   if Ada.Command_Line.Argument_Count not in 1 .. 2 then
      Ada.Text_IO.Put_Line ("usage: lw_laws <corpus directory> [snapshot]");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
      return;
   end if;
   if Ada.Command_Line.Argument_Count = 2 then
      Load_Snapshots (Ada.Command_Line.Argument (2));
   end if;
   declare
      Root : constant String := Ada.Command_Line.Argument (1);
   begin
      for Path of Corpus.List (Root, Snippets => True) loop
         Check_File (Path, Path (Path'First + Root'Length + (if Root (Root'Last) = '/' then 0 else 1) .. Path'Last));
      end loop;
   end;
   Ada.Text_IO.Put_Line
     ("files=" & Files'Image & " parsed=" & Parsed'Image & " refused=" & Refused'Image & " non_canonical="
      & Non_Canonical'Image & " edits=" & Edits_Applied'Image & " edit_refused=" & Edit_Refused'Image & " stale_other_space_descriptors="
      & Stale_Descriptors'Image & " in_files=" & Stale_Files'Image & " snapshotted=" & Snapshotted'Image & " of" & Snapshots.Length'Image);
   Ada.Text_IO.Put_Line
     ("objects=" & Objects'Image & " color_rows=" & Color_Rows'Image & " background=" & Colors (Background)'Image
      & " foreground=" & Colors (Foreground)'Image & " content=" & Colors (Content)'Image & " chrome="
      & Colors (Chrome)'Image & " plot_colors=" & Plot_Colors'Image);
   for Bit in Color_Bit loop
      Law (Parsed = 0 or else Colors (Bit) /= 0, "every kind of colour is read somewhere in the corpus");
   end loop;
exception
   when Error : others =>
      Ada.Text_IO.Put_Line ("law broken: " & Ada.Exceptions.Exception_Message (Error));
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
end Lw_Laws;
