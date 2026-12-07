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
   Value_Mask : constant := 16#7fff_ffff#;

   procedure Canonical (Data : Byte_Array; At_Offset : Big; Value : out U32; After : out Big; Found : out Boolean) with
     Pre  => Data'First = 0,
     Post => (if Found then After in At_Offset + Short_Len .. Data'Length and then Value <= Value_Mask);

   procedure Put_Packed (Target : in out Byte_Array; S : in out Sink; Value : U32) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   type Entry_Array is array (Index range <>) of Type_Map_Entry_Row;
   subtype Entry_Table is Entry_Array with Predicate => Entry_Table'First = 0;

   type Map_Array is array (Index range <>) of Type_Map_Row;
   subtype Map_Table is Map_Array with Predicate => Map_Table'First = 0;

   type Heap_Types_Array is array (Index range <>) of Heap_Types_Row;
   subtype Heap_Types_Table is Heap_Types_Array with Predicate => Heap_Types_Table'First = 0;

   procedure Decode_Map
     (Data        : Byte_Array;
      Base        : Big;
      Section     : U32;
      File_Pool   : U32;
      Pool_Index  : U32;
      Types       : in out Type_Array;
      Words       : in out Word_Array;
      Texts       : in out Text_Array;
      Deviations  : in out Deviation_Array;
      Pend_Row    : in out U32_Array;
      Pend_At     : in out U32_Array;
      Pend_End    : in out U32_Array;
      Counts      : in out Tables;
      Entries     : in out Entry_Array;
      Entry_Count : in out Length;
      Map         : out Type_Map_Row;
      Has_Pool    : out Boolean;
      Pool        : out Type_Pool_Row;
      Fault       : out Boolean;
      State       : in out Status)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Entries'First = 0 and then Base in 0 .. U32_Last
       and then Data'Length <= U32_Last - Base
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length and then Entry_Count <= Entries'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Entry_Count <= Entries'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count);

   procedure Decode_Heap_Types
     (Data       : Byte_Array;
      Base       : Big;
      Section    : U32;
      Pool_Index : U32;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Counts     : in out Tables;
      Head       : out Heap_Types_Row;
      Has_Pool   : out Boolean;
      Pool       : out Type_Pool_Row;
      Fault      : out Boolean;
      State      : in out Status)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Base in 0 .. U32_Last and then Data'Length <= U32_Last - Base
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count);

   procedure Encode_Map
     (Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Entries    : Entry_Array;
      Map        : Type_Map_Row;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre  => Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Pool'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Entries'First = 0
       and then Marks'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks);

   procedure Encode_Heap_Types
     (Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Head       : Heap_Types_Row;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre  => Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Pool'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Marks'First = 0
       and then Sound (S, Marks),
     Post => Sound (S, Marks);

end Lw.Maps;
