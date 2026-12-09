with Lw.Table_Rows;    use Lw.Table_Rows;
with Lw.Derived_Calls; use Lw.Derived_Calls;
with Lw.Graph_Calls;   use Lw.Graph_Calls;
with Lw.Node_Work;     use Lw.Node_Work;
with Lw.Wire_Work;     use Lw.Wire_Work;
with Lw.Draw_Hidden;   use Lw.Draw_Hidden;
with Lw.Nets;          use Lw.Nets;
with Lw.Place_Heap;    use Lw.Place_Heap;
with Lw.Draw_Work;     use Lw.Draw_Work;

package Lw.Diagram_Calls with
  Always_Terminates
is

   subtype All_Images is Image_Row_Array (0 .. Last);
   subtype All_Slots is Slot_Array (0 .. Last);
   subtype All_Pending is Pending_Array (0 .. Last);
   subtype All_Pairs is Pair_Array (0 .. Last);
   subtype All_Nodes is Node_Row_Array (0 .. Last);
   subtype All_Terminals is Terminal_Row_Array (0 .. Last);
   subtype All_Wires is Wire_Row_Array (0 .. Last);
   subtype All_Wire_Ends is Wire_End_Row_Array (0 .. Last);
   subtype All_Segments is Wire_Segment_Row_Array (0 .. Last);
   subtype All_Paths is Path_Array (0 .. Last);
   subtype All_Path_Nodes is Path_Node_Array (0 .. Last);
   subtype All_Flags is Flag_Array (0 .. Last);
   subtype All_Sums is Sum_Array (0 .. Last);
   subtype All_Meetings is Meeting_Array (0 .. Last);
   subtype All_Heap_Items is Heap_Item_Array (0 .. Last);
   subtype All_Type_Refs is Type_Ref_Row_Array (0 .. Last);
   subtype All_Number_Blocks is Number_Block_Row_Array (0 .. Last);
   subtype All_Pane_Slots is Pane_Slot_Row_Array (0 .. Last);
   subtype All_Draw_Slots is Draw_Slot_Array (0 .. Last);
   subtype All_Draws is Draw_Row_Array (0 .. Last);

   type Diagram_Scratch is
     (Slot_Scratch, Pending_Scratch, Pair_Scratch, Path_Scratch, Path_Node_Scratch, Flag_Scratch, Meeting_Scratch,
      Heap_Item_Scratch, Draw_Slot_Scratch, Sum_Scratch);

   type Caps is record
      Pairs      : U64;
      Path_Nodes : U64;
      Meetings   : U64;
      Segments   : U64;
      Items      : U64;
      Slots      : U64;
      Draws      : U64;
   end record with
     Convention => C;

   procedure Scratch_Sizes (Sizes : in out All_Words) with
     Export, Convention => C, External_Name => "lw_spark_diagram_scratch_sizes";

   procedure First_Caps (Objects : U64; Cap : out Caps) with
     Export, Convention => C, External_Name => "lw_spark_graph_first_caps";

   procedure Grow_Caps (Cap : in out Caps; Ok : out U32) with
     Export, Convention => C, External_Name => "lw_spark_graph_grow_caps";

   procedure Nodes
     (Counts : Count_Slots; Cap : Caps; Sections : All_Sections; Records : All_Records; Pool : All_Bytes;
      Objects : All_Objects; References : All_References; Type_Rows : All_Types;
      Versions : Lw.Derived_Calls.All_Versions; Images : All_Images; Link_Lists : All_Link_Lists; Links : All_Links;
      Link_Parts : All_Link_Parts; Texts : All_Text_Rows; Structs : All_Structures; Frames : All_Frames;
      Paths_Of : All_Node_Paths; Facts : All_Facts; Ref_Rows : All_Words; Key : All_Keys; Order : All_Words;
      Attach_Of, Dco_Of : in out All_Words; Slots : in out All_Slots; List_A, List_B : in out All_Words;
      Pend : in out All_Pending; Pairs : in out All_Pairs; Node_Rows : in out All_Nodes; Terms : in out All_Terminals;
      Made : in out Count_Slots; State : out U32)
   with Export, Convention => C, External_Name => "lw_spark_nodes";

   procedure Graph
     (Counts : Count_Slots; Cap : Caps; Sections : All_Sections; Records : All_Records; Pool : All_Bytes;
      Objects : All_Objects; References : All_References; Type_Rows : All_Types; Word_Rows : All_Word_Rows;
      Pools : All_Pools; Versions : Lw.Derived_Calls.All_Versions; Images : All_Images; Link_Lists : All_Link_Lists;
      Links : All_Links; Link_Parts : All_Link_Parts; Texts : All_Text_Rows; Type_Refs : All_Type_Refs;
      Blocks : All_Number_Blocks; Structs : All_Structures; Frames : All_Frames; Paths_Of : All_Node_Paths;
      Facts : All_Facts; Ref_Rows : All_Words; Key : All_Keys; Order : All_Words; Attach_Of, Dco_Of : in out All_Words;
      Slots : in out All_Slots; List_A, List_B : in out All_Words; Pend : in out All_Pending; Pairs : in out All_Pairs;
      Node_Rows : in out All_Nodes; Terms : in out All_Terminals; Wires : in out All_Wires; Ends : in out All_Wire_Ends;
      Paths : in out All_Paths; Path_Nodes : in out All_Path_Nodes; Wire_Of : in out All_Words;
      Hidden : in out All_Flags; Sums : in out All_Sums; Visible, Drawn : in out All_Flags; Parent : in out All_Words;
      Table : in out All_Meetings; Cover_L, Icon_L, Furn_L, Shell_L : in out All_Heap_Items; Segs : in out All_Segments;
      Controls : in out All_Controls; Items : in out All_Text_Rows; Typed, Data_Items, Bound : in out All_Words;
      Pane_Slots : in out All_Pane_Slots; Draw_Slots : in out All_Draw_Slots; Sort_Key : in out All_Keys;
      Draws : in out All_Draws; Made : in out Count_Slots; State : out U32)
   with Export, Convention => C, External_Name => "lw_spark_graph";

end Lw.Diagram_Calls;
