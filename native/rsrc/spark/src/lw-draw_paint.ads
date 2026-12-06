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
     (Pool       : Bytes;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : Lw.Words;
      References : Reference_Row_Array;
      Key        : Keys;
      Order      : Lw.Words;
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      Wires      : Wire_Row_Array;
      Ends       : Wire_End_Row_Array;
      Visible    : Flag_Array;
      Wire_Of    : Lw.Words;
      Slots      : in out Draw_Slot_Array;
      Square     : in out Meeting_Array;
      Rows_A     : in out Lw.Words;
      Order_A    : in out Lw.Words;
      Rows_B     : in out Lw.Words;
      Sort_Key   : in out Lw.Keys;
      Draws      : in out Draw_Row_Array;
      Made       : out Length;
      Ok         : out Boolean)
   with
     Pre  => Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Wires'First = 0
       and then Ends'First = 0 and then Visible'First = 0 and then Visible'Length = Wires'Length
       and then Wire_Of'Length = Objects'Length and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Square'First = 0 and then Rows_A'Length = Objects'Length and then Order_A'Length = Objects'Length
       and then Rows_B'Length = Objects'Length
       and then Sort_Key'Length = Objects'Length and then Draws'First = 0,
     Post => Made <= Draws'Length;

end Lw.Draw_Paint;
