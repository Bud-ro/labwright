with Lw.Records;
with Lw.Tables;

package Lw.Heap_Rows with
  Pure
is

   subtype Heap_Table is Tables.Heap_Rows with
     Predicate => Heap_Table'First = 0;

   subtype Object_Table is Tables.Object_Rows with
     Predicate => Object_Table'First = 0;

   subtype Bounds_Table is Tables.Object_Bounds_Rows with
     Predicate => Bounds_Table'First = 0;

   subtype Color_Table is Tables.Object_Color_Rows with
     Predicate => Color_Table'First = 0;

   subtype Detail_Table is Tables.Object_Detail_Rows with
     Predicate => Detail_Table'First = 0;

   subtype Ref_Table is Tables.Ref_Rows with
     Predicate => Ref_Table'First = 0;

   subtype Text_Run_Table is Tables.Text_Run_Rows with
     Predicate => Text_Run_Table'First = 0;

   subtype Item_Table is Tables.Item_Rows with
     Predicate => Item_Table'First = 0;

   subtype Selector_Range_Table is Tables.Selector_Range_Rows with
     Predicate => Selector_Range_Table'First = 0;

   subtype Selector_String_Table is Tables.Selector_String_Rows with
     Predicate => Selector_String_Table'First = 0;

   subtype Plot_Name_Table is Tables.Plot_Name_Rows with
     Predicate => Plot_Name_Table'First = 0;

   subtype Plot_Color_Table is Tables.Plot_Color_Rows with
     Predicate => Plot_Color_Table'First = 0;

   subtype Constant_Table is Tables.Bd_Constant_Rows with
     Predicate => Constant_Table'First = 0;

   subtype Frames_Table is Tables.Bd_Frames_Rows with
     Predicate => Frames_Table'First = 0;

   subtype Signal_Table is Tables.Bd_Signal_Rows with
     Predicate => Signal_Table'First = 0;

   subtype Primitive_Table is Tables.Bd_Primitive_Rows with
     Predicate => Primitive_Table'First = 0;

   subtype Foreign_Call_Table is Tables.Bd_Foreign_Call_Rows with
     Predicate => Foreign_Call_Table'First = 0;

   type Numeric_Range_Row is record
      Min_Bits : U64;
      Max_Bits : U64;
      Present  : U8;
   end record;

   type Numeric_Range_Rows is array (Position range <>) of Numeric_Range_Row;

   subtype Numeric_Range_Table is Numeric_Range_Rows with
     Predicate => Numeric_Range_Table'First = 0;

   subtype Graph_Table is Tables.Fp_Graph_Rows with
     Predicate => Graph_Table'First = 0;

   type Payload_Class is
     (No_Payload,
      Constant_Payload,
      Frames_Payload,
      Signal_Payload,
      Primitive_Payload,
      Foreign_Call_Payload,
      Numeric_Range_Payload,
      Graph_Payload);

   function Payload_Of (Bd : Boolean; Class : U16) return Payload_Class is
     (if Bd
      then
        (case Class is
           when Records.Bd_Class_Constant => Constant_Payload,
           when Records.Bd_Class_Case_Structure
              | Records.Bd_Class_Disable_Structure
              | Records.Bd_Class_Event_Structure
              | Records.Bd_Class_Stacked_Sequence
           => Frames_Payload,
           when Records.Bd_Class_Signal => Signal_Payload,
           when Records.Bd_Class_Primitive => Primitive_Payload,
           when Records.Bd_Class_Call_Library => Foreign_Call_Payload,
           when others => No_Payload)
      else
        (case Class is
           when Records.Fp_Class_Numeric | Records.Fp_Class_Enum_Ring => Numeric_Range_Payload,
           when Records.Fp_Class_Graph => Graph_Payload,
           when others => No_Payload));

end Lw.Heap_Rows;
