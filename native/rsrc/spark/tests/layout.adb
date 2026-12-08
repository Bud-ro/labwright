with Ada.Text_IO;          use Ada.Text_IO;
with Ada.Characters.Handling;
with Interfaces.C;         use Interfaces.C;
with Interfaces.C.Strings; use Interfaces.C.Strings;
with Lw;
with Lw.Rows;              use Lw.Rows;
with Lw.Rules;             use Lw.Rules;
with Lw.Heap_Format;
with System; use System;
with Lw.Store;
with Lw.Row_Places;        use Lw.Row_Places;
with Lw.Table_Rows;        use Lw.Table_Rows;
with Lw.Coverage_Fields;   use Lw.Coverage_Fields;

procedure Layout is

   type Field_Info is record
      Name    : chars_ptr;
      Doc     : chars_ptr;
      Offset  : unsigned_short;
      Size    : unsigned_short;
      Kind    : unsigned_char;
      Is_Key  : unsigned_char;
      Refers  : unsigned_short;
      Values  : chars_ptr;
   end record with
     Convention => C;

   type Field_Array is array (Natural range 0 .. 63) of Field_Info with
     Convention => C;

   type Field_Access is access constant Field_Array with
     Convention => C;

   type Table_Info is record
      Table       : chars_ptr;
      Name        : chars_ptr;
      Doc         : chars_ptr;
      Fields      : Field_Access;
      Field_Count : unsigned_short;
      Row_Size    : unsigned_short;
      Layer       : unsigned_char;
   end record with
     Convention => C;

   type Info_Access is access constant Table_Info with
     Convention => C;

   function Describe (Table : unsigned_short) return Info_Access with
     Import, Convention => C, External_Name => "lw_describe";

   type Rule_Info is record
      Rule     : unsigned_short;
      Table    : unsigned_short;
      Reserved : unsigned;
      Name     : Span;
      Doc      : Span;
   end record with
     Convention => C;

   type Rule_Array is array (Natural range 0 .. 255) of Rule_Info with
     Convention => C;

   type Rule_Access is access constant Rule_Array with
     Convention => C;

   function Catalogue (Doc : System.Address; Table : unsigned_short; Count : access unsigned) return Rule_Access with
     Import, Convention => C, External_Name => "lw_rows";

   type Byte_Array is array (Natural range 0 .. 2 ** 24) of unsigned_char with
     Convention => C;

   type Byte_Access is access constant Byte_Array with
     Convention => C;

   function Catalogue_Pool (Doc : System.Address; Len : access size_t) return Byte_Access with
     Import, Convention => C, External_Name => "lw_pool";

   function Catalogue_Text (Content : Span) return String is
      Len : aliased size_t := 0;
      P   : constant Byte_Access := Catalogue_Pool (Null_Address, Len'Access);
   begin
      if P = null or else size_t (Content.First) + size_t (Content.Len) > Len then
         return "";
      end if;
      return R : String (1 .. Natural (Content.Len)) do
         for K in R'Range loop
            R (K) := Character'Val (P (Natural (Content.First) + K - 1));
         end loop;
      end return;
   end Catalogue_Text;

   function Header_Code (T : Table_Id) return Natural is (Table_Id'Pos (T));

   Failures : Natural := 0;
   Checks   : Natural := 0;

   procedure Expect (Ok : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Ok then
         Failures := Failures + 1;
         Put_Line ("FAIL " & What);
      end if;
   end Expect;

   type Name_Access is access constant String;

   type Expected_Field is record
      Name   : Name_Access;
      Offset : Natural;
      Size   : Natural;
   end record;

   type Expected_Fields is array (Positive range <>) of Expected_Field;

   procedure Compare (Table : Natural; Name : String; Size : Natural; Fields : Expected_Fields) is
      Info : constant Info_Access := Describe (unsigned_short (Table));
   begin
      Expect (Info /= null, Name & " is described");
      if Info = null then
         return;
      end if;
      Expect (Natural (Info.Row_Size) = Size, Name & " row size" & Info.Row_Size'Image & " /=" & Size'Image);
      Expect (Natural (Info.Field_Count) = Fields'Length, Name & " field count");
      for I in Fields'Range loop
         exit when I - Fields'First >= Natural (Info.Field_Count);
         declare
            F : constant Field_Info := Info.Fields (I - Fields'First);
         begin
            Expect (Value (F.Name) = Fields (I).Name.all, Name & " field name " & Value (F.Name));
            Expect (Natural (F.Offset) = Fields (I).Offset, Name & "." & Fields (I).Name.all & " offset");
            Expect (Natural (F.Size) = Fields (I).Size, Name & "." & Fields (I).Name.all & " size");
         end;
      end loop;
   end Compare;

   function Lower (S : String) return String renames Ada.Characters.Handling.To_Lower;

   generic
      type Field is (<>);
      Table : Natural;
   procedure Names_Match (Prefix : String);

   procedure Names_Match (Prefix : String) is
      Info : constant Info_Access := Describe (unsigned_short (Table));
      Rows_Field : Natural := 0;
   begin
      Expect (Field'Pos (Field'Last) + 1 = Natural (Info.Field_Count), Prefix & " field count");
      for F in Field loop
         declare
            Image : constant String := Lower (Field'Image (F));
            Want  : constant String := Image (Image'First + 2 .. Image'Last);
         begin
            Rows_Field := Field'Pos (F);
            Expect (Rows_Field < Natural (Info.Field_Count)
                    and then Value (Info.Fields (Rows_Field).Name) = Want, Prefix & " field " & Want);
         end;
      end loop;
   end Names_Match;

   X_File_Row : Lw.Rows.File_Row;
   X_Section_Row : Section_Row;
   X_Opaque_Row : Opaque_Row;
   X_Deviation_Row : Deviation_Row;
   X_Word_Row : Word_Row;
   X_Text_Row : Text_Row;
   X_Heap_Row : Heap_Row;
   X_Record_Row : Record_Row;
   X_Item_Row : Item_Row;
   X_Type_Pool_Row : Type_Pool_Row;
   X_Type_Row : Type_Row;
   X_Type_Map_Row : Type_Map_Row;
   X_Type_Map_Entry_Row : Type_Map_Entry_Row;
   X_Heap_Types_Row : Heap_Types_Row;
   X_Data_Space_Row : Data_Space_Row;
   X_Data_Slot_Row : Data_Slot_Row;
   X_Link_List_Row : Link_List_Row;
   X_Link_Row : Link_Row;
   X_Link_Part_Row : Link_Part_Row;
   X_Fault_Row : Fault_Row;
   X_Extent_Row : Extent_Row;

   procedure Sections is new Names_Match (Section_Field, 1);
   procedure Opaques is new Names_Match (Opaque_Field, 2);
   procedure Deviations is new Names_Match (Deviation_Field, 3);
   procedure Heaps is new Names_Match (Heap_Field, 6);
   procedure Records is new Names_Match (Record_Field, 7);
   procedure Items is new Names_Match (Item_Field, 8);
   procedure Word_Names is new Names_Match (Word_Field, Table_Id'Pos (T_Word));
   procedure Text_Names is new Names_Match (Text_Field, Table_Id'Pos (T_Text));
   procedure Data_Space_Names is new Names_Match (Data_Space_Field, Table_Id'Pos (T_Data_Space));
   procedure Data_Slot_Names is new Names_Match (Data_Slot_Field, Table_Id'Pos (T_Data_Slot));
   procedure Link_List_Names is new Names_Match (Link_List_Field, Table_Id'Pos (T_Link_List));
   procedure Link_Names is new Names_Match (Link_Field, Table_Id'Pos (T_Link));
   procedure Link_Part_Names is new Names_Match (Link_Part_Field, Table_Id'Pos (T_Link_Part));
   procedure Text_Block_Names is new Names_Match (Text_Block_Field, Table_Id'Pos (T_Text_Block));
   procedure Number_Block_Names is new Names_Match (Number_Block_Field, Table_Id'Pos (T_Number_Block));
   procedure Number_Record_Names is new Names_Match (Number_Record_Field, Table_Id'Pos (T_Number_Record));
   procedure Digest_Names is new Names_Match (Digest_Field, Table_Id'Pos (T_Digest));
   procedure Version_Names is new Names_Match (Version_Field, Table_Id'Pos (T_Version));
   procedure Save_Record_Names is new Names_Match (Save_Record_Field, Table_Id'Pos (T_Save_Record));
   procedure History_Names is new Names_Match (History_Field, Table_Id'Pos (T_History));
   procedure Font_Table_Names is new Names_Match (Font_Table_Field, Table_Id'Pos (T_Font_Table));
   procedure Font_Names is new Names_Match (Font_Field, Table_Id'Pos (T_Font));
   procedure Type_Ref_Names is new Names_Match (Type_Ref_Field, Table_Id'Pos (T_Type_Ref));
   procedure Icon_Names is new Names_Match (Icon_Field, Table_Id'Pos (T_Icon));
   procedure Image_Names is new Names_Match (Image_Field, Table_Id'Pos (T_Image));
   procedure Picture_Names is new Names_Match (Picture_Field, Table_Id'Pos (T_Picture));
   procedure Picture_Chunk_Names is new Names_Match (Picture_Chunk_Field, Table_Id'Pos (T_Picture_Chunk));
   procedure Code_Names is new Names_Match (Code_Field, Table_Id'Pos (T_Code));
   procedure Code_Region_Names is new Names_Match (Code_Region_Field, Table_Id'Pos (T_Code_Region));
   procedure Code_Import_Names is new Names_Match (Code_Import_Field, Table_Id'Pos (T_Code_Import));
   procedure Code_Fixup_Names is new Names_Match (Code_Fixup_Field, Table_Id'Pos (T_Code_Fixup));
   procedure Tag_Store_Names is new Names_Match (Tag_Store_Field, Table_Id'Pos (T_Tag_Store));
   procedure Tag_Entry_Names is new Names_Match (Tag_Entry_Field, Table_Id'Pos (T_Tag_Entry));
   procedure Variant_Names is new Names_Match (Variant_Field, Table_Id'Pos (T_Variant));
   procedure Icon_Edit_Names is new Names_Match (Icon_Edit_Field, Table_Id'Pos (T_Icon_Edit));
   procedure Icon_Layer_Names is new Names_Match (Icon_Layer_Field, Table_Id'Pos (T_Icon_Layer));
   procedure Print_Names is new Names_Match (Print_Field, Table_Id'Pos (T_Print));
   procedure Metafile_Names is new Names_Match (Metafile_Field, Table_Id'Pos (T_Metafile));
   procedure Metafile_Record_Names is new Names_Match (Metafile_Record_Field, Table_Id'Pos (T_Metafile_Record));
   procedure Text_Record_Names is new Names_Match (Text_Record_Field, Table_Id'Pos (T_Text_Record));
   procedure C_Heap_Names is new Names_Match (C_Heap_Field, Table_Id'Pos (T_C_Heap));
   procedure Directory_Names is new Names_Match (Directory_Field, Table_Id'Pos (T_Directory));
   procedure Directory_Entry_Names is new Names_Match (Directory_Entry_Field, Table_Id'Pos (T_Directory_Entry));

   Of_Undecoded : constant := 13;
   Of_Rows      : constant := 16;
   Of_Classed   : constant := 18;

   function Type_Of (F : Field_Info) return Natural is (Natural (F.Kind));

   Reaches : array (Table_Id) of Boolean := [others => False];

   function Counted (F : Field_Info) return Boolean is
     (Type_Of (F) in Of_Undecoded | Of_Classed
      or else (Type_Of (F) = Of_Rows and then Natural (F.Refers) <= Table_Id'Pos (Table_Id'Last)
               and then Reaches (Table_Id'Val (F.Refers))));

   procedure Find_Reach is
      Changed : Boolean := True;
   begin
      while Changed loop
         Changed := False;
         for T in Table_Id loop
            declare
               Info : constant Info_Access := Describe (unsigned_short (Header_Code (T)));
            begin
               for I in 0 .. Natural (Info.Field_Count) - 1 loop
                  if not Reaches (T) and then Counted (Info.Fields (I)) then
                     Reaches (T) := True;
                     Changed := True;
                  end if;
               end loop;
            end;
         end loop;
      end loop;
   end Find_Reach;

   procedure Coverage_Matches (T : Table_Id) is
      Info  : constant Info_Access := Describe (unsigned_short (Header_Code (T)));
      Got   : constant Coverage_Desc := Lw.Coverage_Fields.Fields (T);
      Ps    : constant Place_Desc := Places (T);
      K     : Natural := 0;
   begin
      for I in 0 .. Natural (Info.Field_Count) - 1 loop
         if Reaches (T) and then Counted (Info.Fields (I)) then
            K := K + 1;
            if K <= Got.Count then
               declare
                  F : constant Coverage_Field := Got.Items (K);
               begin
                  Expect (F.Kind = (case Type_Of (Info.Fields (I)) is
                                      when Of_Rows    => Rows_Field,
                                      when Of_Classed => Classed_Field,
                                      when others     => Undecoded_Field)
                          and then F.Slot < Ps.Count
                          and then Natural (Ps.Items (F.Slot).Offset) = Natural (Info.Fields (I).Offset)
                          and then (Type_Of (Info.Fields (I)) /= Of_Rows
                                    or else Table_Id'Pos (F.Child) = Natural (Info.Fields (I).Refers)),
                          "coverage field " & T'Image & K'Image);
               end;
            end if;
         end if;
      end loop;
      Expect (K = Got.Count, "coverage fields of " & T'Image);
   end Coverage_Matches;

   procedure Size (T : Table_Id; Bits : Natural) is
   begin
      Expect (Natural (Describe (unsigned_short (Header_Code (T))).Row_Size) * 8 = Bits, "row size of " & T'Image);
   end Size;

   Count : aliased unsigned := 0;
   Rules_Table : Rule_Access;
begin

   Compare (0, "File_Row", Lw.Rows.File_Row'Size / 8, [(new String'("kind"), X_File_Row.Kind'Position, X_File_Row.Kind'Size / 8), (new String'("creator"), X_File_Row.Creator'Position, X_File_Row.Creator'Size / 8), (new String'("format"), X_File_Row.Format'Position, X_File_Row.Format'Size / 8), (new String'("wrapper"), X_File_Row.Wrapper'Position, X_File_Row.Wrapper'Size / 8)]);
   Compare (1, "Section_Row", Section_Row'Size / 8, [(new String'("tag"), X_Section_Row.Tag'Position, X_Section_Row.Tag'Size / 8), (new String'("id"), X_Section_Row.Id'Position, X_Section_Row.Id'Size / 8), (new String'("name"), X_Section_Row.Name'Position, X_Section_Row.Name'Size / 8), (new String'("data_order"), X_Section_Row.Data_Order'Position, X_Section_Row.Data_Order'Size / 8), (new String'("name_order"), X_Section_Row.Name_Order'Position, X_Section_Row.Name_Order'Size / 8), (new String'("compressed"), X_Section_Row.Compressed'Position, X_Section_Row.Compressed'Size / 8), (new String'("body_table"), X_Section_Row.Body_Table'Position, X_Section_Row.Body_Table'Size / 8), (new String'("body"), X_Section_Row.Head'Position, X_Section_Row.Head'Size / 8)]);
   Compare (2, "Opaque_Row", Opaque_Row'Size / 8, [(new String'("bytes"), X_Opaque_Row.Content'Position, X_Opaque_Row.Content'Size / 8)]);
   Compare (3, "Deviation_Row", Deviation_Row'Size / 8, [(new String'("rule"), X_Deviation_Row.Rule'Position, X_Deviation_Row.Rule'Size / 8), (new String'("table"), X_Deviation_Row.Table'Position, X_Deviation_Row.Table'Size / 8), (new String'("row"), X_Deviation_Row.Row'Position, X_Deviation_Row.Row'Size / 8), (new String'("bytes"), X_Deviation_Row.Content'Position, X_Deviation_Row.Content'Size / 8)]);
   Compare (4, "Word_Row", Word_Row'Size / 8, [(new String'("value"), X_Word_Row.Value'Position, X_Word_Row.Value'Size / 8)]);
   Compare (5, "Text_Row", Text_Row'Size / 8, [(new String'("text"), X_Text_Row.Content'Position, X_Text_Row.Content'Size / 8)]);
   Compare (6, "Heap_Row", Heap_Row'Size / 8, [(new String'("section"), X_Heap_Row.Section'Position, X_Heap_Row.Section'Size / 8), (new String'("records"), X_Heap_Row.Records_First'Position, (X_Heap_Row.Records_First'Size + X_Heap_Row.Records_Count'Size) / 8), (new String'("tail"), X_Heap_Row.Tail'Position, X_Heap_Row.Tail'Size / 8)]);
   Compare (7, "Record_Row", Record_Row'Size / 8, [(new String'("end"), X_Record_Row.Scope_End'Position, X_Record_Row.Scope_End'Size / 8), (new String'("id"), X_Record_Row.Id'Position, X_Record_Row.Id'Size / 8), (new String'("shape"), X_Record_Row.Shape'Position, X_Record_Row.Shape'Size / 8), (new String'("form"), X_Record_Row.Form'Position, X_Record_Row.Form'Size / 8), (new String'("value"), X_Record_Row.Value'Position, X_Record_Row.Value'Size / 8), (new String'("extent"), X_Record_Row.Extent'Position, X_Record_Row.Extent'Size / 8)]);
   Compare (8, "Item_Row", Item_Row'Size / 8, [(new String'("value"), X_Item_Row.Value'Position, X_Item_Row.Value'Size / 8), (new String'("kind"), X_Item_Row.Kind'Position, X_Item_Row.Kind'Size / 8)]);
   Compare (9, "Type_Pool_Row", Type_Pool_Row'Size / 8, [(new String'("section"), X_Type_Pool_Row.Section'Position, X_Type_Pool_Row.Section'Size / 8), (new String'("types"), X_Type_Pool_Row.Types_First'Position, (X_Type_Pool_Row.Types_First'Size + X_Type_Pool_Row.Types_Count'Size) / 8), (new String'("nested_count"), X_Type_Pool_Row.Nested_Count'Position, X_Type_Pool_Row.Nested_Count'Size / 8), (new String'("top"), X_Type_Pool_Row.Top_First'Position, (X_Type_Pool_Row.Top_First'Size + X_Type_Pool_Row.Top_Count'Size) / 8), (new String'("grammar"), X_Type_Pool_Row.Grammar'Position, X_Type_Pool_Row.Grammar'Size / 8)]);
   Compare (10, "Type_Row", Type_Row'Size / 8, [(new String'("code"), X_Type_Row.Code'Position, X_Type_Row.Code'Size / 8), (new String'("flags"), X_Type_Row.Flags'Position, X_Type_Row.Flags'Size / 8), (new String'("shape"), X_Type_Row.Shape'Position, X_Type_Row.Shape'Size / 8), (new String'("has_label"), X_Type_Row.Has_Label'Position, X_Type_Row.Has_Label'Size / 8), (new String'("label"), X_Type_Row.Label'Position, X_Type_Row.Label'Size / 8), (new String'("a"), X_Type_Row.A'Position, X_Type_Row.A'Size / 8), (new String'("b"), X_Type_Row.B'Position, X_Type_Row.B'Size / 8), (new String'("c"), X_Type_Row.C'Position, X_Type_Row.C'Size / 8), (new String'("words"), X_Type_Row.Words_First'Position, (X_Type_Row.Words_First'Size + X_Type_Row.Words_Count'Size) / 8), (new String'("texts"), X_Type_Row.Texts_First'Position, (X_Type_Row.Texts_First'Size + X_Type_Row.Texts_Count'Size) / 8), (new String'("extra"), X_Type_Row.Extra_First'Position, (X_Type_Row.Extra_First'Size + X_Type_Row.Extra_Count'Size) / 8), (new String'("rest"), X_Type_Row.Rest'Position, X_Type_Row.Rest'Size / 8)]);
   Compare (11, "Type_Map_Row", Type_Map_Row'Size / 8, [(new String'("section"), X_Type_Map_Row.Section'Position, X_Type_Map_Row.Section'Size / 8), (new String'("form"), X_Type_Map_Row.Form'Position, X_Type_Map_Row.Form'Size / 8), (new String'("pool"), X_Type_Map_Row.Pool'Position, X_Type_Map_Row.Pool'Size / 8), (new String'("first"), X_Type_Map_Row.First'Position, X_Type_Map_Row.First'Size / 8), (new String'("entries"), X_Type_Map_Row.Entries_First'Position, (X_Type_Map_Row.Entries_First'Size + X_Type_Map_Row.Entries_Count'Size) / 8)]);
   Compare (12, "Type_Map_Entry_Row", Type_Map_Entry_Row'Size / 8, [(new String'("type"), X_Type_Map_Entry_Row.Type_Index'Position, X_Type_Map_Entry_Row.Type_Index'Size / 8), (new String'("flags"), X_Type_Map_Entry_Row.Flags'Position, X_Type_Map_Entry_Row.Flags'Size / 8)]);
   Compare (13, "Heap_Types_Row", Heap_Types_Row'Size / 8, [(new String'("section"), X_Heap_Types_Row.Section'Position, X_Heap_Types_Row.Section'Size / 8), (new String'("form"), X_Heap_Types_Row.Form'Position, X_Heap_Types_Row.Form'Size / 8), (new String'("a"), X_Heap_Types_Row.A'Position, X_Heap_Types_Row.A'Size / 8), (new String'("b"), X_Heap_Types_Row.B'Position, X_Heap_Types_Row.B'Size / 8), (new String'("pool"), X_Heap_Types_Row.Pool'Position, X_Heap_Types_Row.Pool'Size / 8), (new String'("words"), X_Heap_Types_Row.Words_First'Position, (X_Heap_Types_Row.Words_First'Size + X_Heap_Types_Row.Words_Count'Size) / 8), (new String'("rest"), X_Heap_Types_Row.Rest'Position, X_Heap_Types_Row.Rest'Size / 8)]);
   Compare (14, "Data_Space_Row", Data_Space_Row'Size / 8, [(new String'("section"), X_Data_Space_Row.Section'Position, X_Data_Space_Row.Section'Size / 8), (new String'("slots"), X_Data_Space_Row.Slots_First'Position, (X_Data_Space_Row.Slots_First'Size + X_Data_Space_Row.Slots_Count'Size) / 8), (new String'("rest"), X_Data_Space_Row.Rest'Position, X_Data_Space_Row.Rest'Size / 8)]);
   Compare (15, "Data_Slot_Row", Data_Slot_Row'Size / 8, [(new String'("entry"), X_Data_Slot_Row.Map_Entry'Position, X_Data_Slot_Row.Map_Entry'Size / 8), (new String'("before"), X_Data_Slot_Row.Before'Position, X_Data_Slot_Row.Before'Size / 8), (new String'("value"), X_Data_Slot_Row.Value'Position, X_Data_Slot_Row.Value'Size / 8)]);
   Compare (16, "Link_List_Row", Link_List_Row'Size / 8, [(new String'("section"), X_Link_List_Row.Section'Position, X_Link_List_Row.Section'Size / 8), (new String'("version"), X_Link_List_Row.Version'Position, X_Link_List_Row.Version'Size / 8), (new String'("has_library"), X_Link_List_Row.Has_Library'Position, X_Link_List_Row.Has_Library'Size / 8), (new String'("root"), X_Link_List_Row.Root'Position, X_Link_List_Row.Root'Size / 8), (new String'("library"), X_Link_List_Row.Library'Position, X_Link_List_Row.Library'Size / 8), (new String'("words"), X_Link_List_Row.Words_First'Position, (X_Link_List_Row.Words_First'Size + X_Link_List_Row.Words_Count'Size) / 8), (new String'("links"), X_Link_List_Row.Links_First'Position, (X_Link_List_Row.Links_First'Size + X_Link_List_Row.Links_Count'Size) / 8), (new String'("rest"), X_Link_List_Row.Rest'Position, X_Link_List_Row.Rest'Size / 8)]);
   Compare (17, "Link_Row", Link_Row'Size / 8, [(new String'("kind"), X_Link_Row.Kind'Position, X_Link_Row.Kind'Size / 8), (new String'("parts"), X_Link_Row.Parts_First'Position, (X_Link_Row.Parts_First'Size + X_Link_Row.Parts_Count'Size) / 8)]);
   Compare (18, "Link_Part_Row", Link_Part_Row'Size / 8, [(new String'("kind"), X_Link_Part_Row.Kind'Position, X_Link_Part_Row.Kind'Size / 8), (new String'("slot"), X_Link_Part_Row.Slot'Position, X_Link_Part_Row.Slot'Size / 8), (new String'("value"), X_Link_Part_Row.Value'Position, X_Link_Part_Row.Value'Size / 8), (new String'("extent"), X_Link_Part_Row.Extent'Position, X_Link_Part_Row.Extent'Size / 8), (new String'("bytes"), X_Link_Part_Row.Content'Position, X_Link_Part_Row.Content'Size / 8), (new String'("skipped"), X_Link_Part_Row.Skipped'Position, X_Link_Part_Row.Skipped'Size / 8)]);
   Compare (Table_Id'Pos (T_Fault), "Fault_Row", Fault_Row'Size / 8, [(new String'("section"), X_Fault_Row.Section'Position, X_Fault_Row.Section'Size / 8), (new String'("at"), X_Fault_Row.Offset'Position, X_Fault_Row.Offset'Size / 8), (new String'("reason"), X_Fault_Row.Reason'Position, X_Fault_Row.Reason'Size / 8)]);
   Compare (Table_Id'Pos (T_Extent), "Extent_Row", Extent_Row'Size / 8, [(new String'("table"), X_Extent_Row.Table'Position, X_Extent_Row.Table'Size / 8), (new String'("field"), X_Extent_Row.Field'Position, X_Extent_Row.Field'Size / 8), (new String'("row"), X_Extent_Row.Row'Position, X_Extent_Row.Row'Size / 8), (new String'("at"), X_Extent_Row.Start'Position, X_Extent_Row.Start'Size / 8), (new String'("len"), X_Extent_Row.Len'Position, X_Extent_Row.Len'Size / 8)]);
   Expect (Describe (unsigned_short (Header_Code (Table_Id'Last) + 1)) = null, "no table past the last");
   for T in Table_Id loop
      declare
         Info  : constant Info_Access := Describe (unsigned_short (Header_Code (T)));
         Image : constant String := Lower (Table_Id'Image (T));
      begin
         Expect (Info /= null
                 and then (String'(Value (Info.Table)) = Image (Image'First + 2 .. Image'Last)
                           or else (T = T_Enum_Value and then String'(Value (Info.Table)) = "enum")),
                 "table " & Image);
      end;
   end loop;
   Sections ("section");
   Opaques ("opaque");
   Deviations ("deviation");
   Heaps ("heap");
   Records ("record");
   Items ("item");
   Word_Names ("word");
   Text_Names ("text");
   Data_Space_Names ("data_space");
   Data_Slot_Names ("data_slot");
   Link_List_Names ("link_list");
   Link_Names ("link");
   Link_Part_Names ("link_part");
   Text_Block_Names ("text_block");
   Number_Block_Names ("number_block");
   Number_Record_Names ("number_record");
   Digest_Names ("digest");
   Version_Names ("version");
   Save_Record_Names ("save_record");
   History_Names ("history");
   Font_Table_Names ("font_table");
   Font_Names ("font");
   Type_Ref_Names ("type_ref");
   Icon_Names ("icon");
   Image_Names ("image");
   Picture_Names ("picture");
   Picture_Chunk_Names ("picture_chunk");
   Code_Names ("code");
   Code_Region_Names ("code_region");
   Code_Import_Names ("code_import");
   Code_Fixup_Names ("code_fixup");
   Tag_Store_Names ("tag_store");
   Tag_Entry_Names ("tag_entry");
   Variant_Names ("variant");
   Icon_Edit_Names ("icon_edit");
   Icon_Layer_Names ("icon_layer");
   Print_Names ("print");
   Metafile_Names ("metafile");
   Metafile_Record_Names ("metafile_record");
   Text_Record_Names ("text_record");
   C_Heap_Names ("c_heap");
   Directory_Names ("directory");
   Directory_Entry_Names ("directory_entry");
   Size (T_Text_Block, Text_Block_Row'Size);
   Size (T_Number_Block, Number_Block_Row'Size);
   Size (T_Number_Record, Number_Record_Row'Size);
   Size (T_Digest, Digest_Row'Size);
   Size (T_Version, Version_Row'Size);
   Size (T_Save_Record, Save_Record_Row'Size);
   Size (T_History, History_Row'Size);
   Size (T_Font_Table, Font_Table_Row'Size);
   Size (T_Font, Font_Row'Size);
   Size (T_Type_Ref, Type_Ref_Row'Size);
   Size (T_Icon, Icon_Row'Size);
   Size (T_Image, Image_Row'Size);
   Size (T_Picture, Picture_Row'Size);
   Size (T_Picture_Chunk, Picture_Chunk_Row'Size);
   Size (T_Code, Code_Row'Size);
   Size (T_Code_Region, Code_Region_Row'Size);
   Size (T_Code_Import, Code_Import_Row'Size);
   Size (T_Code_Fixup, Code_Fixup_Row'Size);
   Size (T_Tag_Store, Tag_Store_Row'Size);
   Size (T_Tag_Entry, Tag_Entry_Row'Size);
   Size (T_Variant, Variant_Row'Size);
   Size (T_Icon_Edit, Icon_Edit_Row'Size);
   Size (T_Icon_Layer, Icon_Layer_Row'Size);
   Size (T_Print, Print_Row'Size);
   Size (T_Metafile, Metafile_Row'Size);
   Size (T_Metafile_Record, Metafile_Record_Row'Size);
   Size (T_Text_Record, Text_Record_Row'Size);
   Size (T_C_Heap, C_Heap_Row'Size);
   Size (T_Directory, Directory_Row'Size);
   Size (T_Directory_Entry, Directory_Entry_Row'Size);
   Size (T_Object, Object_Row'Size);
   Size (T_Reference, Reference_Row'Size);
   Size (T_Node, Node_Row'Size);
   Size (T_Terminal, Terminal_Row'Size);
   Size (T_Wire, Wire_Row'Size);
   Size (T_Wire_End, Wire_End_Row'Size);
   Size (T_Wire_Segment, Wire_Segment_Row'Size);
   Size (T_Structure, Structure_Row'Size);
   Size (T_Frame, Frame_Row'Size);
   Size (T_Case_Range, Case_Range_Row'Size);
   Size (T_Constant, Constant_Row'Size);
   Size (T_Control, Control_Row'Size);
   Size (T_Draw, Draw_Row'Size);
   Size (T_Link_Name, Dependency_Name_Row'Size);
   Size (T_Link_Path, Link_Path_Row'Size);
   Size (T_Type_View, Type_View_Row'Size);
   Size (T_Type_Member, Type_Member_Row'Size);
   Size (T_Pane_Slot, Pane_Slot_Row'Size);
   Size (T_Summary, Summary_Row'Size);
   Size (T_Utf8_Text, Utf8_Text_Row'Size);
   Size (T_Coverage, Coverage_Row'Size);
   Size (T_Object_Text, Object_Text_Row'Size);
   Size (T_Label, Label_Row'Size);
   Size (T_Text_Run, Text_Run_Row'Size);
   Size (T_Tag, Tag_Row'Size);
   Size (T_Class, Class_Row'Size);
   Size (T_Attribute, Attribute_Row'Size);
   Size (T_Type_Code, Type_Code_Row'Size);
   Size (T_Link_Kind, Link_Kind_Row'Size);
   Size (T_Refnum_Kind, Named_Code_Row'Size);
   Size (T_Measure_Flavour, Named_Code_Row'Size);
   Size (T_Primitive, Primitive_Row'Size);
   Size (T_Primitive_Terminal, Primitive_Terminal_Row'Size);
   Size (T_Rule, Rule_Info_Row'Size);
   Size (T_Enum_Value, Enum_Value_Row'Size);
   Find_Reach;
   for T in Lw.Store.Stored loop
      Coverage_Matches (T);
   end loop;
   for T in Table_Id range T_Word .. T_Directory_Entry loop
      declare
         Info : constant Info_Access := Describe (unsigned_short (Header_Code (T)));
         Ps   : constant Lw.Row_Places.Place_Desc := Lw.Row_Places.Places (T);
      begin
         if T in Lw.Store.Stored then
            Expect (Natural (Info.Row_Size) = Natural (Lw.Store.Row_Size (T)), "store row size " & T'Image);
         end if;
         if T in Lw.Store.Stored | T_Word | T_Text then
            Expect (Ps.Count = Natural (Info.Field_Count), "store places " & T'Image);
            for I in 0 .. Natural'Min (Ps.Count, Natural (Info.Field_Count)) - 1 loop
               Expect (Natural (Info.Fields (I).Offset) = Natural (Ps.Items (I).Offset)
                       and then Natural (Info.Fields (I).Size) = Natural (Ps.Items (I).Size),
                       "store place " & T'Image & I'Image);
            end loop;
         end if;
      end;
   end loop;
   Rules_Table := Catalogue (Null_Address, unsigned_short (Header_Code (T_Rule)), Count'Access);
   Expect (Natural (Count) = Rule'Pos (Rule'Last) + 1, "rule count");
   for R in Rule loop
      Expect (Natural (Rules_Table (Rule'Pos (R)).Rule) = Rule'Pos (R)
              and then Catalogue_Text (Rules_Table (Rule'Pos (R)).Name) = Lower (Rule'Image (R)), "rule " & Lower (Rule'Image (R)));
      if R in Deviation_Rule then
         Expect (Natural (Rules_Table (Rule'Pos (R)).Table) = Table_Id'Pos (Target (R)), "rule table " & R'Image);
      end if;
   end loop;
   Expect (Lw.Heap_Format.Item_Kind'Pos (Lw.Heap_Format.Number_Fa_Item) = 3, "LW_ITEM_NUMBER_FA");
   Put_Line ("layout checks" & Checks'Image & "  failures" & Failures'Image);
   if Failures /= 0 then
      raise Program_Error;
   end if;
end Layout;
