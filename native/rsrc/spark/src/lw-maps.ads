with Lw.Rows;       use Lw.Rows;
with Lw.Build;      use Lw.Build;
with Lw.Types;      use Lw.Types;
with Lw.Type_Write; use Lw.Type_Write;

package Lw.Maps with
  Pure,
  Always_Terminates
is

   type Map_Form is (Indexed, Inline_Map);

   type Heap_Types_Form is (Compact, One_Word, Inline_Types, Other_Types);

   function Code (F : Map_Form) return U32 is (U32 (Map_Form'Pos (F)));

   function Code (F : Heap_Types_Form) return U32 is (U32 (Heap_Types_Form'Pos (F)));

   Short_Len : constant := 2;
   Long_Len : constant := 4;
   Long_Flag : constant := 16#8000#;
   Long_Bit : constant := 16#8000_0000#;
   Inline_Count_At : constant := 2;
   Inline_Descriptors_At : constant := 4;
   Compact_Len : constant := 4;
   Word_Len : constant := 2;
   Compact_First_At : constant := 2;

   type Entry_Array is array (Index range <>) of Type_Map_Entry_Row;
   subtype Entry_Table is Entry_Array with Predicate => Entry_Table'First = 0;

   type Map_Array is array (Index range <>) of Type_Map_Row;
   subtype Map_Table is Map_Array with Predicate => Map_Table'First = 0;

   type Heap_Types_Array is array (Index range <>) of Heap_Types_Row;
   subtype Heap_Types_Table is Heap_Types_Array with Predicate => Heap_Types_Table'First = 0;

   procedure Decode_Map
     (Data        : Bytes;
      Base        : Big;
      Section     : U32;
      File_Pool   : U32;
      Pool_Index  : U32;
      Types       : in out Type_Table;
      Words       : in out Word_Table;
      Texts       : in out Text_Table;
      Deviations  : in out Deviation_Table;
      Pend_Row    : in out Lw.Words;
      Pend_At     : in out Lw.Words;
      Pend_End    : in out Lw.Words;
      Counts      : in out Tables;
      Entries     : in out Entry_Table;
      Entry_Count : in out Length;
      Map         : out Type_Map_Row;
      Has_Pool    : out Boolean;
      Pool        : out Type_Pool_Row;
      Fault       : out Boolean;
      State       : in out Status)
   with
     Pre  => Base in 0 .. U32_Last and then Data'Length <= U32_Last - Base
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length and then Entry_Count <= Entries'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Entry_Count <= Entries'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count);

   procedure Decode_Heap_Types
     (Data       : Bytes;
      Base       : Big;
      Section    : U32;
      Pool_Index : U32;
      Types      : in out Type_Table;
      Words      : in out Word_Table;
      Texts      : in out Text_Table;
      Deviations : in out Deviation_Table;
      Pend_Row   : in out Lw.Words;
      Pend_At    : in out Lw.Words;
      Pend_End   : in out Lw.Words;
      Counts     : in out Tables;
      Head       : out Heap_Types_Row;
      Has_Pool   : out Boolean;
      Pool       : out Type_Pool_Row;
      Fault      : out Boolean;
      State      : in out Status)
   with
     Pre  => Base in 0 .. U32_Last and then Data'Length <= U32_Last - Base
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count);

   procedure Encode_Map
     (Types      : Type_Table;
      Words      : Word_Table;
      Texts      : Text_Table;
      Pool       : Bytes;
      Deviations : Deviation_Table;
      Type_Dev   : Lw.Words;
      Pools      : Pool_Table;
      Entries    : Entry_Table;
      Map        : Type_Map_Row;
      Base       : Big;
      Target     : in out Bytes;
      Marks      : in out Extent_Table;
      S          : in out Sink)
   with
     Pre  => Sound (S, Marks),
     Post => Sound (S, Marks);

   procedure Encode_Heap_Types
     (Types      : Type_Table;
      Words      : Word_Table;
      Texts      : Text_Table;
      Pool       : Bytes;
      Deviations : Deviation_Table;
      Type_Dev   : Lw.Words;
      Pools      : Pool_Table;
      Head       : Heap_Types_Row;
      Base       : Big;
      Target     : in out Bytes;
      Marks      : in out Extent_Table;
      S          : in out Sink)
   with
     Pre  => Sound (S, Marks),
     Post => Sound (S, Marks);

end Lw.Maps;
