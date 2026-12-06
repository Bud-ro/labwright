with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Wire_Work;   use Lw.Wire_Work;

package Lw.Draw_Hidden with
  Pure,
  Always_Terminates
is

   type Flag_Array is array (Index range <>) of Boolean;

   procedure Hidden_Frames (Objects : Object_Row_Array; Facts : Facts_Array; Hidden : out Flag_Array) with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length and then Hidden'First = 0
       and then Hidden'Length = Objects'Length;

   function Reanchor (Objects : Object_Row_Array; Hidden : Flag_Array; E : Big) return Maybe_Rect with
     Pre => Has_Row (Objects, E) and then Hidden'First = 0 and then Hidden'Length = Objects'Length;

   procedure Visible_Wires
     (Pool    : Bytes;
      Objects : Object_Row_Array;
      Facts   : Facts_Array;
      Attach_Of : U32_Array;
      Predates : Boolean;
      Hidden  : Flag_Array;
      Wires   : Wire_Row_Array;
      Ends    : Wire_End_Row_Array;
      Visible : out Flag_Array)
   with
     Pre => Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Hidden'First = 0
       and then Hidden'Length = Objects'Length and then Wires'First = 0 and then Ends'First = 0
       and then Visible'First = 0 and then Visible'Length = Wires'Length;

   procedure Patch_Anchors
     (Pool    : Bytes;
      Objects : Object_Row_Array;
      Facts   : Facts_Array;
      Attach_Of : U32_Array;
      Predates : Boolean;
      Hidden  : Flag_Array;
      Wires   : Wire_Row_Array;
      Paths   : in out Path_Array;
      Ends    : in out Wire_End_Row_Array)
   with
     Pre => Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Hidden'First = 0
       and then Hidden'Length = Objects'Length and then Wires'First = 0 and then Ends'First = 0
       and then Paths'First = 0 and then Paths'Length = Wires'Length;

end Lw.Draw_Hidden;
