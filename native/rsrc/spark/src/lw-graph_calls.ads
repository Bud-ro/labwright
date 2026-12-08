with Lw.Rows;           use Lw.Rows;
with Lw.Table_Rows;     use Lw.Table_Rows;
with Lw.Graph_Work;     use Lw.Graph_Work;
with Lw.Structure_Work; use Lw.Structure_Work;
with Lw.Derived_Calls;  use Lw.Derived_Calls;
with Lw.Path_Parts;

package Lw.Graph_Calls with
  Always_Terminates
is

   Pool_Slot : constant := Table_Id'Pos (Table_Id'Last) + 1;

   Joined_Slot : constant := Pool_Slot;

   subtype Count_Slots is U64_Array (0 .. Pool_Slot);

   type Graph_Scratch is (Facts_Scratch, Graph_Scope_Scratch, Selector_Scratch, Pool_String_Scratch, Node_Path_Scratch);

   subtype All_Facts is Facts_Array (0 .. Last);
   subtype All_Graph_Scopes is Graph_Scope_Array (0 .. Last);
   subtype All_Selectors is Selector_Array (0 .. Last);
   subtype All_Pool_Strings is Pool_String_Array (0 .. Last);
   subtype All_Structures is Structure_Row_Array (0 .. Last);
   subtype All_Frames is Frame_Row_Array (0 .. Last);
   subtype All_Ranges is Case_Range_Row_Array (0 .. Last);
   subtype All_Constants is Constant_Row_Array (0 .. Last);
   subtype All_Controls is Control_Row_Array (0 .. Last);
   subtype All_Node_Paths is Lw.Path_Parts.Node_Path_Array (0 .. Last);

   Full_State : constant U32 := 2;

   procedure Scratch_Sizes (Sizes : in out All_Words) with
     Export, Convention => C, External_Name => "lw_spark_graph_scratch_sizes";

   procedure Structures
     (Counts     : Count_Slots;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Facts      : in out All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Frame_List : in out All_Words;
      Sel        : in out All_Selectors;
      Strings    : in out All_Pool_Strings;
      Frame_Of   : in out All_Words;
      Structs    : in out All_Structures;
      Frames     : in out All_Frames;
      Ranges     : in out All_Ranges;
      Made       : in out Count_Slots;
      State      : out U32)
   with Export, Convention => C, External_Name => "lw_spark_structures";

   procedure Constants
     (Counts     : Count_Slots;
      Caps       : Count_Slots;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Facts      : in out All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Controls   : in out All_Controls;
      Items      : in out All_Text_Rows;
      Typed      : in out All_Words;
      Elements   : in out All_Constants;
      Dims       : in out All_Word_Rows;
      Parts      : in out All_Text_Rows;
      Rows       : in out All_Constants;
      Dims_Out   : in out All_Word_Rows;
      Parts_Out  : in out All_Text_Rows;
      Prefix     : All_Text_Rows;
      Texts_Out  : in out All_Text_Rows;
      Paths_Of   : in out All_Node_Paths;
      Made       : in out Count_Slots;
      State      : out U32)
   with Export, Convention => C, External_Name => "lw_spark_constants";

end Lw.Graph_Calls;
