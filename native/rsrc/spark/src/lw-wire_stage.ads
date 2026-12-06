with Lw.Rows;        use Lw.Rows;
with Lw.Types;       use Lw.Types;
with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Graph_Refs;  use Lw.Graph_Refs;
with Lw.Node_Work;   use Lw.Node_Work;
with Lw.Wire_Work;   use Lw.Wire_Work;
with Lw.Draw_Hidden; use Lw.Draw_Hidden;
with Lw.Nets;        use Lw.Nets;
with Lw.Place_Heap;  use Lw.Place_Heap;

package Lw.Wire_Stage with
  Pure,
  Always_Terminates
is

   type Wire_Counts is record
      Wires    : Length;
      Ends     : Length;
      Segments : Length;
      Full     : Boolean;
      Failed   : Boolean;
   end record;

   procedure Run
     (Records    : Record_Table;
      Pool       : Bytes;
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
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      Slots      : Slot_Array;
      Wires      : in out Wire_Row_Array;
      Ends       : in out Wire_End_Row_Array;
      Paths      : in out Path_Array;
      Nodes      : in out Path_Node_Array;
      Wire_Of    : in out Lw.Words;
      Hidden     : in out Flag_Array;
      Sums       : in out Sum_Array;
      Visible    : in out Flag_Array;
      Drawn      : in out Flag_Array;
      Parent     : in out Lw.Words;
      Table      : in out Meeting_Array;
      Cover_L    : in out Heap_Item_Array;
      Icon_L     : in out Heap_Item_Array;
      Furn_L     : in out Heap_Item_Array;
      Shell_L    : in out Heap_Item_Array;
      Segs       : in out Wire_Segment_Row_Array;
      N          : out Wire_Counts)
   with
     Pre => Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Wires'First = 0 and then Wires'Length = Objects'Length
       and then Ends'First = 0 and then Paths'First = 0 and then Paths'Length = Objects'Length
       and then Nodes'First = 0 and then Wire_Of'Length = Objects'Length and then Hidden'First = 0
       and then Hidden'Length = Objects'Length and then Sums'First = 0 and then Sums'Length = Objects'Length
       and then Visible'First = 0 and then Visible'Length = Objects'Length
       and then Drawn'First = 0 and then Drawn'Length = Objects'Length and then Parent'Length = Objects'Length
       and then Table'First = 0 and then Cover_L'First = 0 and then Cover_L'Length = Objects'Length
       and then Icon_L'First = 0 and then Icon_L'Length = Objects'Length and then Furn_L'First = 0
       and then Furn_L'Length = Objects'Length and then Shell_L'First = 0 and then Shell_L'Length = Objects'Length
       and then Segs'First = 0,
     Post => N.Wires <= Wires'Length and then N.Ends <= Ends'Length and then N.Segments <= Segs'Length;

end Lw.Wire_Stage;
