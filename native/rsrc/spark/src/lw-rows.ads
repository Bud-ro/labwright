package Lw.Rows with
  Pure
is

   type Table_Id is
     (T_File, T_Section, T_Opaque, T_Deviation, T_Word, T_Text, T_Heap, T_Record, T_Item, T_Type_Pool, T_Type,
      T_Type_Map, T_Type_Map_Entry, T_Heap_Types, T_Data_Space, T_Data_Slot, T_Link_List, T_Link, T_Link_Part,
      T_Text_Block, T_Number_Block, T_Number_Record, T_Digest, T_Version, T_Save_Record, T_History, T_Font_Table,
      T_Font, T_Type_Ref, T_Icon, T_Image, T_Picture, T_Picture_Chunk, T_Code, T_Code_Region, T_Code_Import, T_Code_Fixup, T_Tag_Store, T_Tag_Entry, T_Variant, T_Icon_Edit, T_Icon_Layer,
      T_Print, T_Metafile, T_Metafile_Record, T_Text_Record, T_C_Heap, T_Directory, T_Directory_Entry, T_Fault, T_Object, T_Reference, T_Extent, T_Node, T_Terminal,
      T_Wire, T_Wire_End, T_Wire_Segment, T_Structure, T_Frame, T_Case_Range, T_Constant, T_Control, T_Draw,
      T_Derived_Word, T_Derived_Text, T_Link_Name, T_Link_Path, T_Type_View, T_Type_Member, T_Pane_Slot, T_Summary,
      T_Utf8_Text, T_Coverage, T_Object_Text, T_Label, T_Text_Run, T_Tag, T_Class, T_Attribute, T_Type_Code, T_Link_Kind, T_Refnum_Kind, T_Measure_Flavour,
      T_Primitive, T_Primitive_Terminal, T_Rule, T_Enum_Value);

   function Code (T : Table_Id) return U16 is (U16 (Table_Id'Pos (T)));

   No_Field : constant U16 := U16'Last;

   type Id_Space is (Attribute_Space, Opcode_Space, Reference_Space, List_Space, Token_Space);

   type Value_Kind is
     (Value_Unknown, Value_Number, Value_Flag, Value_Color, Value_Enum, Value_Ordinal, Value_Coordinate, Value_Size,
      Value_Point, Value_Packed_Text, Value_Rect, Value_F64, Value_Oid, Value_Text, Value_String_Table, Value_Path,
      Value_Flattened, Value_Wire_Table);

   type Family is
     (Other_Family, Void_Family, Integer_Family, Float_Family, Complex_Family, Fixed_Point_Family, Enum_Family,
      Boolean_Family, String_Family, Path_Family, Picture_Family, Timestamp_Family, Array_Family, Cluster_Family,
      Variant_Family, Waveform_Family, Refnum_Family, Class_Family, Function_Family, Typedef_Family, Tag_Family);

   subtype Stored_Table is Table_Id range T_File .. T_Directory_Entry;

   type Wrapper is (No_Wrapper, Png_Wrapper);

   type Span is record
      First : U32;
      Len   : U32;
   end record with
     Convention => C;

   for Span use record
      First at 0 range 0 .. 31;
      Len   at 4 range 0 .. 31;
   end record;

   Empty : constant Span := (First => 0, Len => 0);

   type File_Row is record
      Kind    : U32;
      Creator : U32;
      Format  : U16;
      Wrapper : U16;
   end record with
     Convention => C;

   for File_Row use record
      Kind    at 0 range 0 .. 31;
      Creator at 4 range 0 .. 31;
      Format  at 8 range 0 .. 15;
      Wrapper at 10 range 0 .. 15;
   end record;

   type Section_Row is record
      Tag        : U32;
      Id         : I32;
      Name       : Span;
      Data_Order : U32;
      Name_Order : U32;
      Compressed : U16;
      Body_Table : U16;
      Head       : U32;
   end record with
     Convention => C;

   for Section_Row use record
      Tag        at 0 range 0 .. 31;
      Id         at 4 range 0 .. 31;
      Name       at 8 range 0 .. 63;
      Data_Order at 16 range 0 .. 31;
      Name_Order at 20 range 0 .. 31;
      Compressed at 24 range 0 .. 15;
      Body_Table at 26 range 0 .. 15;
      Head       at 28 range 0 .. 31;
   end record;

   type Opaque_Row is record
      Content : Span;
   end record with
     Convention => C;

   for Opaque_Row use record
      Content at 0 range 0 .. 63;
   end record;

   type Deviation_Row is record
      Rule    : U16;
      Table   : U16;
      Row     : U32;
      Content : Span;
   end record with
     Convention => C;

   for Deviation_Row use record
      Rule    at 0 range 0 .. 15;
      Table   at 2 range 0 .. 15;
      Row     at 4 range 0 .. 31;
      Content at 8 range 0 .. 63;
   end record;

   type Word_Row is record
      Value : U32;
   end record with
     Convention => C;

   for Word_Row use record
      Value at 0 range 0 .. 31;
   end record;

   type Text_Row is record
      Content : Span;
   end record with
     Convention => C;

   for Text_Row use record
      Content at 0 range 0 .. 63;
   end record;

   type Heap_Row is record
      Section       : U32;
      Records_First : U32;
      Records_Count : U32;
      Tail          : Span;
   end record with
     Convention => C;

   for Heap_Row use record
      Section       at 0 range 0 .. 31;
      Records_First at 4 range 0 .. 31;
      Records_Count at 8 range 0 .. 31;
      Tail          at 12 range 0 .. 63;
   end record;

   type Record_Row is record
      Scope_End : U32;
      Id        : U16;
      Shape     : U8;
      Form      : U8;
      Value     : U32;
      Extent    : U32;
   end record with
     Convention => C;

   for Record_Row use record
      Scope_End at 0 range 0 .. 31;
      Id        at 4 range 0 .. 15;
      Shape     at 6 range 0 .. 7;
      Form      at 7 range 0 .. 7;
      Value     at 8 range 0 .. 31;
      Extent    at 12 range 0 .. 31;
   end record;

   type Item_Row is record
      Value : U32;
      Kind  : U32;
   end record with
     Convention => C;

   for Item_Row use record
      Value at 0 range 0 .. 31;
      Kind  at 4 range 0 .. 31;
   end record;

   type Type_Pool_Row is record
      Section      : U32;
      Types_First  : U32;
      Types_Count  : U32;
      Nested_Count : U32;
      Top_First    : U32;
      Top_Count    : U32;
      Grammar      : U32;
   end record with
     Convention => C;

   for Type_Pool_Row use record
      Section      at 0 range 0 .. 31;
      Types_First  at 4 range 0 .. 31;
      Types_Count  at 8 range 0 .. 31;
      Nested_Count at 12 range 0 .. 31;
      Top_First    at 16 range 0 .. 31;
      Top_Count    at 20 range 0 .. 31;
      Grammar      at 24 range 0 .. 31;
   end record;

   type Type_Row is record
      Code        : U8;
      Flags       : U8;
      Shape       : U8;
      Has_Label   : U8;
      Label       : Span;
      A           : U32;
      B           : U32;
      C           : U32;
      Words_First : U32;
      Words_Count : U32;
      Texts_First : U32;
      Texts_Count : U32;
      Extra_First : U32;
      Extra_Count : U32;
      Rest        : Span;
   end record with
     Convention => C;

   for Type_Row use record
      Code        at 0 range 0 .. 7;
      Flags       at 1 range 0 .. 7;
      Shape       at 2 range 0 .. 7;
      Has_Label   at 3 range 0 .. 7;
      Label       at 4 range 0 .. 63;
      A           at 12 range 0 .. 31;
      B           at 16 range 0 .. 31;
      C           at 20 range 0 .. 31;
      Words_First at 24 range 0 .. 31;
      Words_Count at 28 range 0 .. 31;
      Texts_First at 32 range 0 .. 31;
      Texts_Count at 36 range 0 .. 31;
      Extra_First at 40 range 0 .. 31;
      Extra_Count at 44 range 0 .. 31;
      Rest        at 48 range 0 .. 63;
   end record;

   type Type_Map_Row is record
      Section       : U32;
      Form          : U32;
      Pool          : U32;
      First         : U32;
      Entries_First : U32;
      Entries_Count : U32;
   end record with
     Convention => C;

   for Type_Map_Row use record
      Section       at 0 range 0 .. 31;
      Form          at 4 range 0 .. 31;
      Pool          at 8 range 0 .. 31;
      First         at 12 range 0 .. 31;
      Entries_First at 16 range 0 .. 31;
      Entries_Count at 20 range 0 .. 31;
   end record;

   type Type_Map_Entry_Row is record
      Type_Index : U32;
      Flags      : U32;
   end record with
     Convention => C;

   for Type_Map_Entry_Row use record
      Type_Index at 0 range 0 .. 31;
      Flags      at 4 range 0 .. 31;
   end record;

   type Heap_Types_Row is record
      Section     : U32;
      Form        : U32;
      A           : U32;
      B           : U32;
      Pool        : U32;
      Words_First : U32;
      Words_Count : U32;
      Rest        : Span;
   end record with
     Convention => C;

   for Heap_Types_Row use record
      Section     at 0 range 0 .. 31;
      Form        at 4 range 0 .. 31;
      A           at 8 range 0 .. 31;
      B           at 12 range 0 .. 31;
      Pool        at 16 range 0 .. 31;
      Words_First at 20 range 0 .. 31;
      Words_Count at 24 range 0 .. 31;
      Rest        at 28 range 0 .. 63;
   end record;

   type Data_Space_Row is record
      Section     : U32;
      Slots_First : U32;
      Slots_Count : U32;
      Rest        : Span;
   end record with
     Convention => C;

   for Data_Space_Row use record
      Section     at 0 range 0 .. 31;
      Slots_First at 4 range 0 .. 31;
      Slots_Count at 8 range 0 .. 31;
      Rest        at 12 range 0 .. 63;
   end record;

   type Data_Slot_Row is record
      Map_Entry : U32;
      Before    : Span;
      Value     : Span;
   end record with
     Convention => C;

   for Data_Slot_Row use record
      Map_Entry at 0 range 0 .. 31;
      Before    at 4 range 0 .. 63;
      Value     at 12 range 0 .. 63;
   end record;

   type Link_List_Row is record
      Section     : U32;
      Version     : U16;
      Has_Library : U16;
      Root        : U32;
      Library     : Span;
      Words_First : U32;
      Words_Count : U32;
      Links_First : U32;
      Links_Count : U32;
      Rest        : Span;
   end record with
     Convention => C;

   for Link_List_Row use record
      Section     at 0 range 0 .. 31;
      Version     at 4 range 0 .. 15;
      Has_Library at 6 range 0 .. 15;
      Root        at 8 range 0 .. 31;
      Library     at 12 range 0 .. 63;
      Words_First at 20 range 0 .. 31;
      Words_Count at 24 range 0 .. 31;
      Links_First at 28 range 0 .. 31;
      Links_Count at 32 range 0 .. 31;
      Rest        at 36 range 0 .. 63;
   end record;

   type Link_Row is record
      Kind        : U32;
      Parts_First : U32;
      Parts_Count : U32;
   end record with
     Convention => C;

   for Link_Row use record
      Kind        at 0 range 0 .. 31;
      Parts_First at 4 range 0 .. 31;
      Parts_Count at 8 range 0 .. 31;
   end record;

   type Link_Part_Row is record
      Kind    : U16;
      Slot    : U16;
      Value   : U32;
      Extent  : U32;
      Content : Span;
      Skipped : Span;
   end record with
     Convention => C;

   for Link_Part_Row use record
      Kind    at 0 range 0 .. 15;
      Slot    at 2 range 0 .. 15;
      Value   at 4 range 0 .. 31;
      Extent  at 8 range 0 .. 31;
      Content at 12 range 0 .. 63;
      Skipped at 20 range 0 .. 63;
   end record;

   type Fault_Row is record
      Section : U32;
      Offset  : U32;
      Reason  : U32;
   end record with
     Convention => C;

   for Fault_Row use record
      Section at 0 range 0 .. 31;
      Offset  at 4 range 0 .. 31;
      Reason  at 8 range 0 .. 31;
   end record;

   type Extent_Row is record
      Table    : U16;
      Field    : U16;
      Row      : U32;
      Start    : U32;
      Len      : U32;
   end record with
     Convention => C;

   for Extent_Row use record
      Table    at 0 range 0 .. 15;
      Field    at 2 range 0 .. 15;
      Row      at 4 range 0 .. 31;
      Start    at 8 range 0 .. 31;
      Len      at 12 range 0 .. 31;
   end record;

   type Section_Array is array (Index range <>) of Section_Row;
   subtype Section_Table is Section_Array with
       Predicate => Section_Table'First = 0;

   type Opaque_Array is array (Index range <>) of Opaque_Row;
   subtype Opaque_Table is Opaque_Array with
       Predicate => Opaque_Table'First = 0;

   type Deviation_Array is array (Index range <>) of Deviation_Row;
   subtype Deviation_Table is Deviation_Array with
       Predicate => Deviation_Table'First = 0;

   type Heap_Array is array (Index range <>) of Heap_Row;
   subtype Heap_Table is Heap_Array with
       Predicate => Heap_Table'First = 0;

   type Record_Array is array (Index range <>) of Record_Row;
   subtype Record_Table is Record_Array with
       Predicate => Record_Table'First = 0;

   type Item_Array is array (Index range <>) of Item_Row;
   subtype Item_Table is Item_Array with
       Predicate => Item_Table'First = 0;

   type Extent_Array is array (Index range <>) of Extent_Row;
   subtype Extent_Table is Extent_Array with
       Predicate => Extent_Table'First = 0;

end Lw.Rows;
