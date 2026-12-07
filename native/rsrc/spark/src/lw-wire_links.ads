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
     (Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Types      : Type_Array;
      Pools      : Pool_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Slots      : Slot_Array;
      Wires      : in out Wire_Row_Array;
      Ends       : in out Wire_End_Row_Array)
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Wires'First = 0 and then Ends'First = 0;

end Lw.Wire_Links;
