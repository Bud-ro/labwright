with Lw.Types;      use Lw.Types;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Graph_Refs; use Lw.Graph_Refs;
with Lw.Node_Work;  use Lw.Node_Work;

package Lw.Wire_Links with
  Pure,
  Always_Terminates
is

   procedure Link
     (Pool       : Bytes;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : Lw.Words;
      References : Reference_Row_Array;
      Key        : Keys;
      Order      : Lw.Words;
      Types      : Type_Table;
      Pools      : Pool_Table;
      Words      : Word_Table;
      Texts      : Text_Table;
      Slots      : Slot_Array;
      Wires      : in out Wire_Row_Array;
      Ends       : in out Wire_End_Row_Array)
   with
     Pre => Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Wires'First = 0 and then Ends'First = 0;

end Lw.Wire_Links;
