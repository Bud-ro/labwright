with Lw.Container;
with Lw.Records;
with Lw.Tables;

package Lw.Heap with
  Pure,
  Always_Terminates
is

   use type Lw.Tables.Heap_Kind;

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

   Max_Rows : constant := 2 ** 31 - 1;
   Max_Walked : constant := U32_Last;

   subtype Row_Index is Offset range 0 .. Max_Rows - 1;
   subtype Total is Offset range 0 .. Max_Walked;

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

   type Payload_State (Class : Payload_Class := No_Payload) is record
      case Class is
         when No_Payload =>
            null;

         when Constant_Payload =>
            Constant_Value : Tables.Bd_Constant_Row;

         when Frames_Payload =>
            Frames : Tables.Bd_Frames_Row;

         when Signal_Payload =>
            Signal : Tables.Bd_Signal_Row;

         when Primitive_Payload =>
            Primitive : Tables.Bd_Primitive_Row;

         when Foreign_Call_Payload =>
            Call : Tables.Bd_Foreign_Call_Row;

         when Numeric_Range_Payload =>
            Numeric : Numeric_Range_Row;

         when Graph_Payload =>
            Graph : Tables.Fp_Graph_Row;
      end case;
   end record;

   type Object_State is record
      Object  : Tables.Object_Row;
      Color   : Tables.Object_Color_Row;
      Detail  : Tables.Object_Detail_Row;
      Payload : Payload_State;
      Top     : U32;
      Left    : U32;
   end record;

   type Frame is record
      Row         : Row_Index;
      Parent      : I32;
      Base_Groups : Offset;
      State       : Object_State;
   end record with
     Predicate => I64 (Frame.Parent) in None .. Frame.Row - 1;

   type Frame_Array is array (Position range <>) of Frame;

   subtype Frame_Stack is Frame_Array with
     Predicate => Frame_Stack'First = 0;

   type Tally is record
      Heaps            : Total;
      Objects          : Total;
      Bounds           : Total;
      Colors           : Total;
      Details          : Total;
      Refs             : Total;
      Text_Runs        : Total;
      Items            : Total;
      Selector_Ranges  : Total;
      Selector_Strings : Total;
      Plot_Names       : Total;
      Plot_Colors      : Total;
      Constants        : Total;
      Frame_Rows       : Total;
      Signals          : Total;
      Primitives       : Total;
      Calls            : Total;
      Numerics         : Total;
      Graphs           : Total;
      Strings          : Total;
   end record;

   No_Rows : constant Tally := (others => 0);

   function Within (C : Tally; Limit : Offset) return Boolean is
     (Limit <= Max_Walked
      and then Tables.Min_Record_Bytes * C.Heaps <= Limit
      and then Tables.Min_Object_Bytes * C.Objects <= Limit
      and then Tables.Min_Record_Bytes * C.Bounds <= Limit
      and then Tables.Min_Record_Bytes * C.Colors <= Limit
      and then Tables.Min_Record_Bytes * C.Details <= Limit
      and then Tables.Min_Record_Bytes * C.Refs <= Limit
      and then Tables.Min_Record_Bytes * C.Text_Runs <= Limit
      and then Tables.Min_Record_Bytes * C.Items <= Limit
      and then Tables.Min_Record_Bytes * C.Selector_Ranges <= Limit
      and then Tables.Min_Record_Bytes * C.Selector_Strings <= Limit
      and then Tables.Min_Record_Bytes * C.Plot_Names <= Limit
      and then Tables.Min_Record_Bytes * C.Plot_Colors <= Limit
      and then Tables.Min_Record_Bytes * C.Constants <= Limit
      and then Tables.Min_Record_Bytes * C.Frame_Rows <= Limit
      and then Tables.Min_Record_Bytes * C.Signals <= Limit
      and then Tables.Min_Record_Bytes * C.Primitives <= Limit
      and then Tables.Min_Record_Bytes * C.Calls <= Limit
      and then Tables.Min_Record_Bytes * C.Numerics <= Limit
      and then Tables.Min_Record_Bytes * C.Graphs <= Limit
      and then C.Strings <= Limit);

   function Walk_Budget (File_Length : Offset; Inflated_Length : Offset) return Offset is
     (Offset'Min (File_Length + Inflated_Length, Max_Walked))
   with Pre => File_Length <= Tables.Max_File_Bytes and then Inflated_Length <= Tables.Max_Inflated_Bytes;

   First_Stack_Depth : constant := 64;
   Row_Slack : constant := 8;
   Bytes_Per_Object : constant := 24;
   Bytes_Per_Bounds : constant := 64;
   Bytes_Per_Color : constant := 80;
   Bytes_Per_Detail : constant := 160;
   Bytes_Per_Ref : constant := 40;
   Bytes_Per_Text_Run : constant := 96;
   Bytes_Per_Item : constant := 32;
   Bytes_Per_Selector_Row : constant := 512;
   Bytes_Per_Plot_Row : constant := 240;
   Bytes_Per_Constant : constant := 512;
   Bytes_Per_Frames : constant := 1024;
   Bytes_Per_Signal : constant := 192;
   Bytes_Per_Primitive : constant := 512;
   Bytes_Per_Foreign_Call : constant := 1024;
   Bytes_Per_Numeric_Range : constant := 512;
   Bytes_Per_Graph : constant := 4096;

   procedure Measure (Rows : Container.Section_Table; Budget : Total; Heap_Bytes : out Total; Sections : out Offset)
   with Post => Heap_Bytes <= Budget and then Sections <= Rows'Length;

   function Estimate (Heap_Bytes : Total; Sections : Total) return Tally is
     (if Heap_Bytes = 0
      then No_Rows
      else
        (Heaps            => Sections,
         Objects          => Heap_Bytes / Bytes_Per_Object + Row_Slack,
         Bounds           => Heap_Bytes / Bytes_Per_Bounds + Row_Slack,
         Colors           => Heap_Bytes / Bytes_Per_Color + Row_Slack,
         Details          => Heap_Bytes / Bytes_Per_Detail + Row_Slack,
         Refs             => Heap_Bytes / Bytes_Per_Ref + Row_Slack,
         Text_Runs        => Heap_Bytes / Bytes_Per_Text_Run + Row_Slack,
         Items            => Heap_Bytes / Bytes_Per_Item + Row_Slack,
         Selector_Ranges  => Heap_Bytes / Bytes_Per_Selector_Row + Row_Slack,
         Selector_Strings => Heap_Bytes / Bytes_Per_Selector_Row + Row_Slack,
         Plot_Names       => Heap_Bytes / Bytes_Per_Plot_Row + Row_Slack,
         Plot_Colors      => Heap_Bytes / Bytes_Per_Plot_Row + Row_Slack,
         Constants        => Heap_Bytes / Bytes_Per_Constant + Row_Slack,
         Frame_Rows       => Heap_Bytes / Bytes_Per_Frames + Row_Slack,
         Signals          => Heap_Bytes / Bytes_Per_Signal + Row_Slack,
         Primitives       => Heap_Bytes / Bytes_Per_Primitive + Row_Slack,
         Calls            => Heap_Bytes / Bytes_Per_Foreign_Call + Row_Slack,
         Numerics         => Heap_Bytes / Bytes_Per_Numeric_Range + Row_Slack,
         Graphs           => Heap_Bytes / Bytes_Per_Graph + Row_Slack,
         Strings          => Heap_Bytes));

   function Stack_Bound (Rows : Container.Section_Table) return Offset with
     Post => Stack_Bound'Result in 1 .. U32_Last / Tables.Min_Object_Bytes + 1;

   procedure Walk
     (File             : Bytes;
      Rows             : Container.Section_Table;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Stack            : in out Frame_Stack;
      Heaps            : in out Heap_Table;
      Objects          : in out Object_Table;
      Bounds           : in out Bounds_Table;
      Colors           : in out Color_Table;
      Details          : in out Detail_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Constants        : in out Constant_Table;
      Frame_Rows       : in out Frames_Table;
      Signals          : in out Signal_Table;
      Primitives       : in out Primitive_Table;
      Calls            : in out Foreign_Call_Table;
      Numerics         : in out Numeric_Range_Table;
      Graphs           : in out Graph_Table;
      Strings          : in out Bytes;
      C                : out Tally;
      Stack_Overflow   : out Boolean)
   with
     Pre  =>
       File'Length <= Tables.Max_File_Bytes
       and then Rows'Length <= Max_Rows
       and then Inflated_Length <= Tables.Max_Inflated_Bytes
       and then Inflated_Length <= Inflated'Length,
     Post => Within (C, Walk_Budget (File'Length, Inflated_Length));

   procedure Group_Refs (Objects : in out Object_Table; Source : Ref_Table; Target : in out Ref_Table);

   procedure Group_Plot_Names (Graphs : in out Graph_Table; Source : Plot_Name_Table; Target : in out Plot_Name_Table);

   procedure Group_Plot_Colors
     (Graphs : in out Graph_Table; Source : Plot_Color_Table; Target : in out Plot_Color_Table);

end Lw.Heap;
