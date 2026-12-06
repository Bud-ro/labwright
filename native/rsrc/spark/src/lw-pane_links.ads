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
     (Sections   : Section_Table;
      Pool       : Bytes;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Types      : Type_Table;
      Pools      : Pool_Table;
      Words      : Word_Table;
      Type_Refs  : Type_Ref_Row_Array;
      Blocks     : Number_Block_Row_Array;
      Typed      : Lw.Words;
      Controls   : in out Control_Row_Array;
      Items      : in out Lw.Words;
      Bound      : in out Lw.Words)
   with
     Pre => Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Type_Refs'First = 0 and then Blocks'First = 0 and then Controls'First = 0
       and then Items'Length >= Typed'Length and then Bound'Length >= Typed'Length;

   procedure Diagram_Terminals
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : Lw.Words;
      References : Reference_Row_Array;
      Key        : Keys;
      Order      : Lw.Words;
      Slots      : Slot_Array;
      Nodes      : Node_Row_Array;
      Controls   : in out Control_Row_Array)
   with
     Pre => Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Nodes'First = 0 and then Controls'First = 0;

   procedure Pane_Slots
     (Sections  : Section_Table;
      Types     : Type_Table;
      Pools     : Pool_Table;
      Words     : Word_Table;
      Type_Refs : Type_Ref_Row_Array;
      Controls  : Control_Row_Array;
      Slots_Out : in out Pane_Slot_Row_Array;
      Made      : out Length;
      Full      : out Boolean)
   with
     Pre  => Type_Refs'First = 0 and then Controls'First = 0 and then Slots_Out'First = 0,
     Post => Made <= Slots_Out'Length;

end Lw.Pane_Links;
