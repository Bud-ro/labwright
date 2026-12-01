with Lw.Heap;
with Lw.Heap_Records;
with Lw.Heap_Rows;
with Lw.Records;
with Lw.Tables;

package Lw.Heap_Section with
  Pure,
  Always_Terminates
is

   use Lw.Heap;
   use Lw.Heap_Records;

   subtype Object_Table is Heap_Rows.Object_Table;
   subtype Bounds_Table is Heap_Rows.Bounds_Table;
   subtype Color_Table is Heap_Rows.Color_Table;
   subtype Detail_Table is Heap_Rows.Detail_Table;
   subtype Ref_Table is Heap_Rows.Ref_Table;
   subtype Text_Run_Table is Heap_Rows.Text_Run_Table;
   subtype Item_Table is Heap_Rows.Item_Table;
   subtype Selector_Range_Table is Heap_Rows.Selector_Range_Table;
   subtype Selector_String_Table is Heap_Rows.Selector_String_Table;
   subtype Plot_Name_Table is Heap_Rows.Plot_Name_Table;
   subtype Plot_Color_Table is Heap_Rows.Plot_Color_Table;
   subtype Constant_Table is Heap_Rows.Constant_Table;
   subtype Frames_Table is Heap_Rows.Frames_Table;
   subtype Signal_Table is Heap_Rows.Signal_Table;
   subtype Primitive_Table is Heap_Rows.Primitive_Table;
   subtype Foreign_Call_Table is Heap_Rows.Foreign_Call_Table;
   subtype Numeric_Range_Table is Heap_Rows.Numeric_Range_Table;
   subtype Graph_Table is Heap_Rows.Graph_Table;

   function Placed
     (Refs             : Ref_Table;
      Items            : Item_Table;
      Selector_Strings : Selector_String_Table;
      Plot_Names       : Plot_Name_Table;
      Plot_Colors      : Plot_Color_Table;
      C                : Tally) return Boolean
   is (Items_Within (Items, C.Items, C.Strings)
       and then Pool_Within (Selector_Strings, C.Selector_Strings, C.Strings)
       and then Refs_Within (Refs, C.Refs, C.Objects)
       and then Names_Within (Plot_Names, C.Plot_Names, C.Graphs, C.Strings)
       and then Colors_Within (Plot_Colors, C.Plot_Colors, C.Graphs));

   procedure Walk
     (A                : Bytes;
      Lo               : Offset;
      Hi               : Offset;
      Kind             : Tables.Heap_Kind;
      Walked           : Offset;
      Stack            : in out Frame_Array;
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
      C                : in out Tally;
      Stack_Overflow   : in out Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Stack'First = 0
       and then Lo <= Hi
       and then Hi <= A'Length
       and then Hi - Lo >= Records.Min_Body_Length
       and then Walked <= Max_Walked
       and then Hi - Lo <= Max_Walked - Walked
       and then Within (C, Walked)
       and then Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
       and then Objects_Within (Objects, C.Objects, Links (C))
       and then Constants_Within (Constants, C.Constants, C.Strings)
       and then Calls_Within (Calls, C.Calls, C.Strings),
     Post =>
       Within (C, Walked + (Hi - Lo))
       and then C.Objects >= C.Objects'Old
       and then Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
       and then Objects_Within (Objects, C.Objects, Links (C))
       and then Constants_Within (Constants, C.Constants, C.Strings)
       and then Calls_Within (Calls, C.Calls, C.Strings)
       and then
         (if Stack'Length > (Hi - Lo) / Tables.Min_Object_Bytes then Stack_Overflow = Stack_Overflow'Old);

end Lw.Heap_Section;
