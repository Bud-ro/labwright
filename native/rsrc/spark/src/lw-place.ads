with Lw.Rows;        use Lw.Rows;
with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Wire_Work;   use Lw.Wire_Work;
with Lw.Place_Heap;  use Lw.Place_Heap;

package Lw.Place with
  Pure,
  Always_Terminates
is

   procedure Finish
     (Records   : Record_Array;
      Pool      : Byte_Array;
      Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Attach_Of : U32_Array;
      Predates  : Boolean;
      Cover_L   : Heap_Item_Array;
      Icon_L    : Heap_Item_Array;
      Furn_L    : Heap_Item_Array;
      Shell_L   : Heap_Item_Array;
      N         : Counts;
      Paths     : Path_Array;
      Nodes     : Path_Node_Array;
      Wires     : in out Wire_Row_Array;
      Ends      : in out Wire_End_Row_Array;
      Segs      : in out Wire_Segment_Row_Array;
      Made      : out Length;
      Ok        : out Boolean)
   with
     Pre  => Records'First = 0 and then Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0
       and then Facts'Length = Objects'Length and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length
       and then Cover_L'First = 0 and then Icon_L'First = 0 and then Furn_L'First = 0 and then Shell_L'First = 0
       and then N (Cover) <= Cover_L'Length and then N (Icons) <= Icon_L'Length
       and then N (Furniture) <= Furn_L'Length and then N (Shells) <= Shell_L'Length and then Paths'First = 0
       and then Nodes'First = 0 and then Wires'First = 0 and then Paths'Length = Wires'Length and then Ends'First = 0
       and then Segs'First = 0,
     Post => Made <= Segs'Length;

end Lw.Place;
