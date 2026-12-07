with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Draw_Hidden; use Lw.Draw_Hidden;
with Lw.Draw_Work;   use Lw.Draw_Work;
with Lw.Nets;        use Lw.Nets;

package Lw.Draw_Marks with
  Pure,
  Always_Terminates
is

   procedure Clear (Table : in out Meeting_Array);

   procedure Put (Table : in out Meeting_Array; R : Rect; Value : U32; Ok : in out Boolean) with
     Pre => Table'First = 0;

   function Get (Table : Meeting_Array; R : Rect) return U32 with
     Pre => Table'First = 0;

   procedure Prepare
     (Pool      : Byte_Array;
      Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Attach_Of : U32_Array;
      Dco_Of    : U32_Array;
      Predates  : Boolean;
      Hidden    : Flag_Array;
      Wires     : Wire_Row_Array;
      Ends      : Wire_End_Row_Array;
      Visible   : Flag_Array;
      Slots     : out Draw_Slot_Array;
      Taken     : in out Meeting_Array;
      Ok        : out Boolean)
   with
     Pre => Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Dco_Of'First = 0
       and then Dco_Of'Length = Objects'Length and then Hidden'First = 0 and then Hidden'Length = Objects'Length
       and then Wires'First = 0 and then Ends'First = 0 and then Visible'First = 0
       and then Visible'Length = Wires'Length and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Taken'First = 0;

end Lw.Draw_Marks;
