with Lw.Rows;          use Lw.Rows;
with Lw.Types;         use Lw.Types;
with Lw.Table_Rows;    use Lw.Table_Rows;
with Lw.Graph_Work;    use Lw.Graph_Work;
with Lw.Graph_Refs;    use Lw.Graph_Refs;
with Lw.Link_Paths;    use Lw.Link_Paths;
with Lw.Summaries;     use Lw.Summaries;
with Lw.Node_Work;     use Lw.Node_Work;
with Lw.Path_Parts;

package Lw.Node_Build with
  Pure,
  Always_Terminates
is

   type Build_State is record
      Nodes   : Length;
      Pending : Length;
      Pairs   : Length;
      Failed  : Boolean;
   end record;

   function Room
     (S : Build_State; Nodes : Node_Row_Array; Pend : Pending_Array; Pairs : Pair_Array) return Boolean
   is (Nodes'First = 0 and then Pend'First = 0 and then Pairs'First = 0 and then S.Nodes <= Nodes'Length
       and then S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length);

   procedure Build
     (Sections   : Section_Array;
      Images     : Image_Row_Array;
      Link_Lists : Link_List_Row_Array;
      Links      : Link_Row_Array;
      Link_Parts : Link_Part_Row_Array;
      Texts      : Text_Array;
      Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Structures : Structure_Row_Array;
      Frames     : Frame_Row_Array;
      Paths_Of   : Lw.Path_Parts.Node_Path_Array;
      Slots      : in out Slot_Array;
      List_A     : in out U32_Array;
      List_B     : in out U32_Array;
      Nodes      : in out Node_Row_Array;
      Pend       : in out Pending_Array;
      Pairs      : in out Pair_Array;
      S          : out Build_State)
   with
     Pre  => Sections'First = 0 and then Texts'First = 0 and then Records'First = 0 and then Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List_A'First = 0 and then List_B'First = 0 and then Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Images'First = 0 and then Link_Lists'First = 0 and then Links'First = 0 and then Link_Parts'First = 0
       and then Structures'First = 0 and then Frames'First = 0 and then Paths_Of'First = 0
       and then Paths_Of'Length = Objects'Length and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then List_A'Length = Objects'Length and then List_B'Length = Objects'Length and then Nodes'First = 0
       and then Pend'First = 0 and then Pairs'First = 0,
     Post => Room (S, Nodes, Pend, Pairs);

end Lw.Node_Build;
