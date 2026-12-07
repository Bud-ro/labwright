with Lw.Rows;       use Lw.Rows;
with Lw.Build;      use Lw.Build;
with Lw.Types;      use Lw.Types;
with Lw.Type_Write; use Lw.Type_Write;
with Lw.Maps;       use Lw.Maps;
with Lw.Container_Relabel;

package Lw.Typed with
  Pure,
  Always_Terminates
is

   Tag_Vctp : constant U32 := 16#5643_5450#;
   Tag_Tm80 : constant U32 := 16#544d_3830#;
   Tag_Dthp : constant U32 := 16#4454_4850#;

   type Fault_Array is array (Index range <>) of Fault_Row;
   subtype Fault_Table is Fault_Array with Predicate => Fault_Table'First = 0;

   type Typed_Counts is record
      Pools      : Length;
      Maps       : Length;
      Entries    : Length;
      Heap_Types : Length;
      Faults     : Length;
      Opaques    : Length;
   end record;

   procedure Convert
     (Sections   : in out Section_Array;
      Opaques    : in out Opaque_Array;
      Pool       : Byte_Array;
      Scratch    : in out Byte_Array;
      Echo       : in out Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Maps       : in out Map_Array;
      Entries    : in out Entry_Array;
      Heap_Types : in out Heap_Types_Array;
      Faults     : in out Fault_Array;
      Dropped    : in out Byte_Array;
      Renumber   : in out U32_Array;
      Counts     : in out Tables;
      Typed      : in out Typed_Counts;
      State      : in out Status)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Scratch'First = 0
       and then Echo'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Maps'First = 0
       and then Entries'First = 0 and then Heap_Types'First = 0 and then Faults'First = 0 and then Dropped'First = 0
       and then Renumber'First = 0 and then Pool'Length <= U32_Last
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length
       and then Typed.Pools <= Pools'Length and then Typed.Maps <= Maps'Length
       and then Typed.Entries <= Entries'Length and then Typed.Heap_Types <= Heap_Types'Length
       and then Typed.Faults <= Faults'Length and then Typed.Opaques <= Opaques'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length
       and then Typed.Pools <= Pools'Length and then Typed.Maps <= Maps'Length
       and then Typed.Entries <= Entries'Length and then Typed.Heap_Types <= Heap_Types'Length
       and then Typed.Faults <= Faults'Length and then Typed.Opaques <= Opaques'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count)
       and then Lw.Container_Relabel.Layout_Kept (Sections'Old, Sections);

   procedure Encode_Section
     (S_Row      : Section_Row;
      Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entries    : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre  => Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Pool'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Maps'First = 0
       and then Entries'First = 0 and then Heap_Types'First = 0 and then Marks'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks);

   function Is_Typed (Body_Table : U16) return Boolean is
     (Body_Table = Code (T_Type_Pool) or else Body_Table = Code (T_Type_Map)
      or else Body_Table = Code (T_Heap_Types));

end Lw.Typed;
