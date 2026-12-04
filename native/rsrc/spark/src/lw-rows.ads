package Lw.Rows with
  Pure
is

   type Table_Id is
     (T_File, T_Section, T_Opaque, T_Deviation, T_Word, T_Text, T_Heap, T_Record, T_Item, T_Type_Pool, T_Type,
      T_Type_Map, T_Type_Map_Entry, T_Heap_Types, T_Data_Space, T_Data_Slot, T_Link_List, T_Link, T_Link_Part,
      T_Fault, T_Object, T_Reference, T_Extent, T_Tag, T_Class, T_Attribute, T_Type_Code, T_Link_Kind, T_Rule);

   function Code (T : Table_Id) return U16 is (U16 (Table_Id'Pos (T)));

   subtype Stored_Table is Table_Id range T_File .. T_Link_Part;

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
      Words_First : U32;
      Words_Count : U32;
      Texts_First : U32;
      Texts_Count : U32;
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
      Words_First at 20 range 0 .. 31;
      Words_Count at 24 range 0 .. 31;
      Texts_First at 28 range 0 .. 31;
      Texts_Count at 32 range 0 .. 31;
      Rest        at 36 range 0 .. 63;
   end record;

   type Type_Map_Row is record
      Section       : U32;
      Form          : U32;
      Pool          : U32;
      Entries_First : U32;
      Entries_Count : U32;
   end record with
     Convention => C;

   for Type_Map_Row use record
      Section       at 0 range 0 .. 31;
      Form          at 4 range 0 .. 31;
      Pool          at 8 range 0 .. 31;
      Entries_First at 12 range 0 .. 31;
      Entries_Count at 16 range 0 .. 31;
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
      Name_First  : U32;
      Name_Count  : U32;
      Path        : U32;
      Parts_First : U32;
      Parts_Count : U32;
   end record with
     Convention => C;

   for Link_Row use record
      Kind        at 0 range 0 .. 31;
      Name_First  at 4 range 0 .. 31;
      Name_Count  at 8 range 0 .. 31;
      Path        at 12 range 0 .. 31;
      Parts_First at 16 range 0 .. 31;
      Parts_Count at 20 range 0 .. 31;
   end record;

   type Link_Part_Row is record
      Kind    : U16;
      Slot    : U16;
      Value   : U32;
      Extent  : U32;
      Content : Span;
   end record with
     Convention => C;

   for Link_Part_Row use record
      Kind    at 0 range 0 .. 15;
      Slot    at 2 range 0 .. 15;
      Value   at 4 range 0 .. 31;
      Extent  at 8 range 0 .. 31;
      Content at 12 range 0 .. 63;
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

   type I16 is range -(2 ** 15) .. 2 ** 15 - 1 with
     Size => 16;

   type Edge is (Left, Top, Right, Bottom);

   type Bounds is array (Edge) of I16 with
     Convention => C, Component_Size => 16;

   type Object_Row is record
      Oid        : U32;
      Opener     : U32;
      Parent     : U32;
      Subtree    : U32;
      Class_Code : U16;
      Heap       : U16;
      Flags      : U32;
      Box        : Bounds;
      Has_Bounds : U32;
      Label      : Span;
      Type_Row   : U32;
   end record with
     Convention => C;

   for Object_Row use record
      Oid        at 0 range 0 .. 31;
      Opener     at 4 range 0 .. 31;
      Parent     at 8 range 0 .. 31;
      Subtree    at 12 range 0 .. 31;
      Class_Code at 16 range 0 .. 15;
      Heap       at 18 range 0 .. 15;
      Flags      at 20 range 0 .. 31;
      Box        at 24 range 0 .. 63;
      Has_Bounds at 32 range 0 .. 31;
      Label      at 36 range 0 .. 63;
      Type_Row   at 44 range 0 .. 31;
   end record;

   type Reference_Row is record
      Owner      : U32;
      Opener     : U32;
      Target_Oid : U32;
      Target     : U32;
      Kind       : U32;
   end record with
     Convention => C;

   for Reference_Row use record
      Owner      at 0 range 0 .. 31;
      Opener     at 4 range 0 .. 31;
      Target_Oid at 8 range 0 .. 31;
      Target     at 12 range 0 .. 31;
      Kind       at 16 range 0 .. 31;
   end record;

   type Extent_Row is record
      Table    : U16;
      Reserved : U16;
      Row      : U32;
      Start    : U32;
      Len      : U32;
   end record with
     Convention => C;

   for Extent_Row use record
      Table    at 0 range 0 .. 15;
      Reserved at 2 range 0 .. 15;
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

end Lw.Rows;
