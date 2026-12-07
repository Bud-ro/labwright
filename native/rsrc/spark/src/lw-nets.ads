with Lw.Types;       use Lw.Types;
with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Wire_Work;   use Lw.Wire_Work;
with Lw.Draw_Hidden; use Lw.Draw_Hidden;

package Lw.Nets with
  Pure,
  Always_Terminates
is

   type Meeting_Key is record
      Space : U32;
      Shown : Boolean;
      Box   : Boolean;
      V0    : I32;
      V1    : I32;
      V2    : I32;
      V3    : I32;
   end record with
     Convention => C;

   type Meeting_Slot is record
      Key  : Meeting_Key;
      Wire : U32;
      Used : Boolean;
   end record with
     Convention => C;

   type Meeting_Array is array (Index range <>) of Meeting_Slot;

   function Slot_Of (H : U64; Room : Length) return Big with
     Pre  => Room > 0,
     Post => Slot_Of'Result in 0 .. Room - 1;

   function Next_Slot (At_Slot : Big; Room : Length) return Big with
     Pre  => At_Slot in 0 .. Room - 1,
     Post => Next_Slot'Result in 0 .. Room - 1;

   procedure Join
     (Pool      : Byte_Array;
      Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Attach_Of : U32_Array;
      Predates  : Boolean;
      Types     : Type_Array;
      Pools     : Pool_Array;
      Words     : Word_Array;
      Paths     : Path_Array;
      Nodes     : Path_Node_Array;
      Visible   : Flag_Array;
      Ends      : Wire_End_Row_Array;
      Wires     : in out Wire_Row_Array;
      Parent    : in out U32_Array;
      Table     : in out Meeting_Array;
      Ok        : out Boolean)
   with
     Pre => Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Parent'First = 0 and then Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Paths'First = 0
       and then Nodes'First = 0 and then Visible'First = 0 and then Ends'First = 0 and then Wires'First = 0
       and then Paths'Length = Wires'Length and then Visible'Length = Wires'Length
       and then Parent'Length = Wires'Length and then Table'First = 0;

end Lw.Nets;
