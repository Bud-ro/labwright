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
     (Sections   : in out Section_Table;
      Opaques    : in out Opaque_Table;
      Pool       : Bytes;
      Scratch    : in out Bytes;
      Echo       : in out Bytes;
      Types      : in out Type_Table;
      Words      : in out Word_Table;
      Texts      : in out Text_Table;
      Deviations : in out Deviation_Table;
      Pend_Row   : in out Lw.Words;
      Pend_At    : in out Lw.Words;
      Pend_End   : in out Lw.Words;
      Type_Dev   : in out Lw.Words;
      Pools      : in out Pool_Table;
      Maps       : in out Map_Table;
      Entries    : in out Entry_Table;
      Heap_Types : in out Heap_Types_Table;
      Faults     : in out Fault_Table;
      Dropped    : in out Bytes;
      Renumber   : in out Lw.Words;
      Counts     : in out Tables;
      Typed      : in out Typed_Counts;
      State      : in out Status)
   with
     Pre  => Pool'Length <= U32_Last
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
      Types      : Type_Table;
      Words      : Word_Table;
      Texts      : Text_Table;
      Pool       : Bytes;
      Deviations : Deviation_Table;
      Type_Dev   : Lw.Words;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entries    : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Base       : Big;
      Target     : in out Bytes;
      Marks      : in out Extent_Table;
      S          : in out Sink)
   with
     Pre  => Sound (S, Marks),
     Post => Sound (S, Marks);

   function Is_Typed (Body_Table : U16) return Boolean is
     (Body_Table = Code (T_Type_Pool) or else Body_Table = Code (T_Type_Map)
      or else Body_Table = Code (T_Heap_Types));

end Lw.Typed;
