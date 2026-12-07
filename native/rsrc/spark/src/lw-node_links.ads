with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Graph_Refs; use Lw.Graph_Refs;
with Lw.Node_Work;  use Lw.Node_Work;

package Lw.Node_Links with
  Pure,
  Always_Terminates
is

   procedure Index_Slots
     (Objects    : Object_Row_Array;
      Structures : Structure_Row_Array;
      Frames     : Frame_Row_Array;
      Slots      : out Slot_Array)
   with
     Pre => Objects'First = 0 and then Slots'First = 0 and then Slots'Length = Objects'Length;

   procedure Wire_Terminals
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : Slot_Array;
      Terms      : in out Terminal_Row_Array)
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Terms'First = 0;

   procedure Panel_Controls
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : Slot_Array;
      Nodes      : in out Node_Row_Array)
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Nodes'First = 0;

end Lw.Node_Links;
