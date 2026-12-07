with Lw.Types;      use Lw.Types;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Graph_Refs; use Lw.Graph_Refs;
with Lw.Node_Work;  use Lw.Node_Work;

package Lw.Node_Emit with
  Pure,
  Always_Terminates
is

   procedure Emit
     (Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Types      : Type_Array;
      Frames     : Frame_Row_Array;
      Predates   : Boolean;
      Attach_Of  : U32_Array;
      Slots      : in out Slot_Array;
      Nodes      : in out Node_Row_Array;
      Pend       : Pending_Array;
      Pairs      : Pair_Array;
      Terms      : in out Terminal_Row_Array;
      Made       : out Length;
      Ok         : out Boolean)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Types'First = 0 and then Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Frames'First = 0 and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length
       and then Slots'First = 0 and then Slots'Length = Objects'Length and then Nodes'First = 0
       and then Pend'First = 0 and then Pairs'First = 0 and then Terms'First = 0,
     Post => Made <= Terms'Length;

end Lw.Node_Emit;
