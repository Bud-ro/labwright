with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Graph_Refs;  use Lw.Graph_Refs;
with Lw.Draw_Hidden; use Lw.Draw_Hidden;
with Lw.Draw_Work;   use Lw.Draw_Work;
with Lw.Nets;        use Lw.Nets;

package Lw.Draw_Paint with
  Pure,
  Always_Terminates
is

   procedure Paint
     (Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      Wires      : Wire_Row_Array;
      Ends       : Wire_End_Row_Array;
      Visible    : Flag_Array;
      Wire_Of    : U32_Array;
      Slots      : in out Draw_Slot_Array;
      Square     : in out Meeting_Array;
      Rows_A     : in out U32_Array;
      Order_A    : in out U32_Array;
      Rows_B     : in out U32_Array;
      Sort_Key   : in out U64_Array;
      Draws      : in out Draw_Row_Array;
      Made       : out Length;
      Ok         : out Boolean)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Wire_Of'First = 0 and then Rows_A'First = 0 and then Order_A'First = 0 and then Rows_B'First = 0 and then Sort_Key'First = 0 and then Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Wires'First = 0
       and then Ends'First = 0 and then Visible'First = 0 and then Visible'Length = Wires'Length
       and then Wire_Of'Length = Objects'Length and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Square'First = 0 and then Rows_A'Length = Objects'Length and then Order_A'Length = Objects'Length
       and then Rows_B'Length = Objects'Length
       and then Sort_Key'Length = Objects'Length and then Draws'First = 0,
     Post => Made <= Draws'Length;

end Lw.Draw_Paint;
