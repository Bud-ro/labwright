with Lw.Rows;       use Lw.Rows;
with Lw.Types;      use Lw.Types;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Graph_Refs; use Lw.Graph_Refs;
with Lw.Node_Work;  use Lw.Node_Work;

package Lw.Pane_Links with
  Pure,
  Always_Terminates
is

   procedure Pane_Terminals
     (Sections   : Section_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Types      : Type_Array;
      Pools      : Pool_Array;
      Words      : Word_Array;
      Type_Refs  : Type_Ref_Row_Array;
      Blocks     : Number_Block_Row_Array;
      Typed      : U32_Array;
      Controls   : in out Control_Row_Array;
      Items      : in out U32_Array;
      Bound      : in out U32_Array)
   with
     Pre => Sections'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Typed'First = 0 and then Items'First = 0 and then Bound'First = 0 and then Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Type_Refs'First = 0 and then Blocks'First = 0 and then Controls'First = 0
       and then Items'Length >= Typed'Length and then Bound'Length >= Typed'Length;

   procedure Diagram_Terminals
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : Slot_Array;
      Nodes      : Node_Row_Array;
      Controls   : in out Control_Row_Array)
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Nodes'First = 0 and then Controls'First = 0;

   procedure Pane_Slots
     (Sections  : Section_Array;
      Types     : Type_Array;
      Pools     : Pool_Array;
      Words     : Word_Array;
      Type_Refs : Type_Ref_Row_Array;
      Controls  : Control_Row_Array;
      Slots_Out : in out Pane_Slot_Row_Array;
      Made      : out Length;
      Full      : out Boolean)
   with
     Pre  => Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Type_Refs'First = 0 and then Controls'First = 0 and then Slots_Out'First = 0,
     Post => Made <= Slots_Out'Length;

end Lw.Pane_Links;
