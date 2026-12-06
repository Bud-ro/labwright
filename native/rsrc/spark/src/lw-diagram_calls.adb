with Lw.Rows;  use Lw.Rows;
with Lw.Graph_Context;
with Lw.Attach;
with Lw.Node_Build;
with Lw.Node_Emit;
with Lw.Node_Links;
with Lw.Wire_Stage;
with Lw.Controls;
with Lw.Pane_Links;
with Lw.Draw_Marks;
with Lw.Draw_Paint;

package body Lw.Diagram_Calls is

   Valid_State   : constant U32 := 0;
   Invalid_State : constant U32 := 1;

   function Counted (Count : U64) return Boolean is (Count <= U32_Last);

   function Last_Of (Count : U64) return Big is (Big (Count) - 1) with
     Pre => Counted (Count);

   function Slot (T : Table_Id) return Big is (Table_Id'Pos (T));

   function All_Counted (Counts : Count_Slots) return Boolean is (for all C of Counts => Counted (C));

   function Top (Counts : Count_Slots; T : Table_Id) return Big is (Big (Counts (Slot (T))) - 1)
   with
     Pre  => All_Counted (Counts),
     Post => Top'Result in -1 .. Index'Last;

   procedure Shift_Items (Controls : in out Control_Row_Array; Base : U64) with
     Pre => Base <= U32_Last
   is
   begin
      for K in Controls'Range loop
         if Big (Controls (K).Items_First) + Big (Base) <= U32_Last then
            Controls (K).Items_First := Controls (K).Items_First + U32 (Base);
         end if;
      end loop;
   end Shift_Items;

   procedure Scratch_Sizes (Sizes : in out All_Words) is
   begin
      Sizes (Diagram_Scratch'Pos (Slot_Scratch)) := Slot_Array'Component_Size / 8;
      Sizes (Diagram_Scratch'Pos (Pending_Scratch)) := Pending_Array'Component_Size / 8;
      Sizes (Diagram_Scratch'Pos (Pair_Scratch)) := Pair_Array'Component_Size / 8;
      Sizes (Diagram_Scratch'Pos (Path_Scratch)) := Path_Array'Component_Size / 8;
      Sizes (Diagram_Scratch'Pos (Path_Node_Scratch)) := Path_Node_Array'Component_Size / 8;
      Sizes (Diagram_Scratch'Pos (Flag_Scratch)) := Flag_Array'Component_Size / 8;
      Sizes (Diagram_Scratch'Pos (Meeting_Scratch)) := Meeting_Array'Component_Size / 8;
      Sizes (Diagram_Scratch'Pos (Heap_Item_Scratch)) := Heap_Item_Array'Component_Size / 8;
      Sizes (Diagram_Scratch'Pos (Draw_Slot_Scratch)) := Draw_Slot_Array'Component_Size / 8;
   end Scratch_Sizes;

   procedure Graph
     (Counts     : Count_Slots;
      Cap        : Caps;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Versions   : Lw.Derived_Calls.All_Versions;
      Images     : All_Images;
      Link_Lists : All_Link_Lists;
      Links      : All_Links;
      Link_Parts : All_Link_Parts;
      Texts      : All_Text_Rows;
      Type_Refs  : All_Type_Refs;
      Blocks     : All_Number_Blocks;
      Structs    : All_Structures;
      Frames     : All_Frames;
      Paths_Of   : All_Node_Paths;
      Facts      : in out All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Attach_Of  : in out All_Words;
      Dco_Of     : in out All_Words;
      Slots      : in out All_Slots;
      List_A     : in out All_Words;
      List_B     : in out All_Words;
      Pend       : in out All_Pending;
      Pairs      : in out All_Pairs;
      Node_Rows  : in out All_Nodes;
      Terms      : in out All_Terminals;
      Wires      : in out All_Wires;
      Ends       : in out All_Wire_Ends;
      Paths      : in out All_Paths;
      Path_Nodes : in out All_Path_Nodes;
      Wire_Of    : in out All_Words;
      Hidden     : in out All_Flags;
      Visible    : in out All_Flags;
      Drawn      : in out All_Flags;
      Parent     : in out All_Words;
      Table      : in out All_Meetings;
      Cover_L    : in out All_Heap_Items;
      Icon_L     : in out All_Heap_Items;
      Furn_L     : in out All_Heap_Items;
      Shell_L    : in out All_Heap_Items;
      Segs       : in out All_Segments;
      Controls   : in out All_Controls;
      Items      : in out All_Text_Rows;
      Typed      : in out All_Words;
      Data_Items : in out All_Words;
      Bound      : in out All_Words;
      Pane_Slots : in out All_Pane_Slots;
      Draw_Slots : in out All_Draw_Slots;
      Sort_Key   : in out All_Keys;
      Draws      : in out All_Draws;
      Made       : in out Count_Slots;
      State      : out U32)
   is
      N        : Big;
      N_Refs   : Big;
      Ok       : Boolean;
      S        : Lw.Node_Build.Build_State;
      Terminals : Length;
      Predates : Boolean;
      W        : Lw.Wire_Stage.Wire_Counts;
      C        : Lw.Controls.Control_Counts;
      Slot_Count : Length;
      Slots_Full : Boolean;
      Draw_Count : Length;
   begin
      State := Invalid_State;
      if not All_Counted (Counts) or else not Counted (Cap.Pairs) or else not Counted (Cap.Path_Nodes)
        or else not Counted (Cap.Meetings) or else not Counted (Cap.Segments) or else not Counted (Cap.Items)
        or else not Counted (Cap.Slots) or else not Counted (Cap.Draws)
      then
         return;
      end if;
      if Counts (Slot (T_Object)) = 0 then
         Made (Slot (T_Node)) := 0;
         Made (Slot (T_Terminal)) := 0;
         Made (Slot (T_Wire)) := 0;
         Made (Slot (T_Wire_End)) := 0;
         Made (Slot (T_Wire_Segment)) := 0;
         Made (Slot (T_Control)) := 0;
         Made (Slot (T_Draw)) := 0;
         Lw.Pane_Links.Pane_Slots
           (Sections (0 .. Top (Counts, T_Section)), Type_Rows (0 .. Top (Counts, T_Type)),
            Pools (0 .. Top (Counts, T_Type_Pool)), Word_Rows (0 .. Top (Counts, T_Word)),
            Type_Refs (0 .. Top (Counts, T_Type_Ref)), Controls (0 .. -1), Pane_Slots (0 .. Last_Of (Cap.Slots)),
            Slot_Count, Slots_Full);
         if Slots_Full then
            State := Full_State;
            return;
         end if;
         Made (Slot (T_Pane_Slot)) := U64 (Slot_Count);
         State := Valid_State;
         return;
      end if;
      N := Big (Counts (Slot (T_Object)));
      N_Refs := Big (Counts (Slot (T_Reference)));
      Lw.Graph_Context.Build
        (Sections (0 .. Top (Counts, T_Section)), Heaps (0 .. Top (Counts, T_Heap)),
         Records (0 .. Top (Counts, T_Record)), Pool (0 .. Last_Of (Counts (Pool_Slot))),
         Objects (0 .. N - 1), References (0 .. N_Refs - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1),
         Scopes (0 .. Top (Counts, T_Record)), Key (0 .. N - 1), Order (0 .. N - 1), Ok);
      if not Ok then
         return;
      end if;
      Predates := Lw.Graph_Context.Predates
        (Sections (0 .. Top (Counts, T_Section)), Versions (0 .. Top (Counts, T_Version)));
      Lw.Attach.Build
        (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Attach_Of (0 .. N - 1), Dco_Of (0 .. N - 1));
      Lw.Node_Links.Index_Slots
        (Objects (0 .. N - 1), Structs (0 .. Top (Counts, T_Structure)),
         Frames (0 .. Top (Counts, T_Frame)), Slots (0 .. N - 1));
      Lw.Node_Build.Build
        (Sections (0 .. Top (Counts, T_Section)), Images (0 .. Top (Counts, T_Image)),
         Link_Lists (0 .. Top (Counts, T_Link_List)), Links (0 .. Top (Counts, T_Link)),
         Link_Parts (0 .. Top (Counts, T_Link_Part)), Texts (0 .. Top (Counts, T_Text)),
         Records (0 .. Top (Counts, T_Record)), Pool (0 .. Last_Of (Counts (Pool_Slot))),
         Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Structs (0 .. Top (Counts, T_Structure)),
         Frames (0 .. Top (Counts, T_Frame)), Paths_Of (0 .. N - 1), Slots (0 .. N - 1),
         List_A (0 .. N - 1), List_B (0 .. N - 1), Node_Rows (0 .. N - 1), Pend (0 .. N - 1),
         Pairs (0 .. Last_Of (Cap.Pairs)), S);
      if S.Failed then
         State := Full_State;
         return;
      end if;
      Lw.Node_Emit.Emit
        (Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. N - 1), Facts (0 .. N - 1),
         Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1), Key (0 .. N - 1), Order (0 .. N - 1),
         Type_Rows (0 .. Top (Counts, T_Type)), Frames (0 .. Top (Counts, T_Frame)),
         Predates, Attach_Of (0 .. N - 1), Slots (0 .. N - 1), Node_Rows (0 .. S.Nodes - 1), Pend (0 .. S.Pending - 1),
         Pairs (0 .. S.Pairs - 1), Terms (0 .. N - 1), Terminals, Ok);
      if not Ok then
         return;
      end if;
      Lw.Node_Links.Wire_Terminals
        (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Slots (0 .. N - 1), Terms (0 .. Terminals - 1));
      Lw.Node_Links.Panel_Controls
        (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Slots (0 .. N - 1), Node_Rows (0 .. S.Nodes - 1));
      Lw.Wire_Stage.Run
        (Records (0 .. Top (Counts, T_Record)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. N - 1),
         Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1), Key (0 .. N - 1),
         Order (0 .. N - 1), Type_Rows (0 .. Top (Counts, T_Type)), Pools (0 .. Top (Counts, T_Type_Pool)),
         Word_Rows (0 .. Top (Counts, T_Word)), Texts (0 .. Top (Counts, T_Text)), Attach_Of (0 .. N - 1), Predates,
         Slots (0 .. N - 1), Wires (0 .. N - 1), Ends (0 .. N_Refs - 1), Paths (0 .. N - 1),
         Path_Nodes (0 .. Last_Of (Cap.Path_Nodes)), Wire_Of (0 .. N - 1), Hidden (0 .. N - 1), Visible (0 .. N - 1),
         Drawn (0 .. N - 1), Parent (0 .. N - 1), Table (0 .. Last_Of (Cap.Meetings)), Cover_L (0 .. N - 1),
         Icon_L (0 .. N - 1), Furn_L (0 .. N - 1), Shell_L (0 .. N - 1), Segs (0 .. Last_Of (Cap.Segments)), W);
      if W.Full then
         State := Full_State;
         return;
      end if;
      if W.Failed then
         return;
      end if;
      Lw.Draw_Marks.Prepare
        (Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. N - 1), Facts (0 .. N - 1), Attach_Of (0 .. N - 1),
         Dco_Of (0 .. N - 1), Predates, Hidden (0 .. N - 1), Wires (0 .. W.Wires - 1), Ends (0 .. W.Ends - 1),
         Visible (0 .. W.Wires - 1), Draw_Slots (0 .. N - 1), Table (0 .. Last_Of (Cap.Meetings)), Ok);
      if not Ok then
         State := Full_State;
         return;
      end if;
      Lw.Draw_Paint.Paint
        (Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1),
         References (0 .. N_Refs - 1), Key (0 .. N - 1), Order (0 .. N - 1), Attach_Of (0 .. N - 1), Predates,
         Wires (0 .. W.Wires - 1), Ends (0 .. W.Ends - 1), Visible (0 .. W.Wires - 1), Wire_Of (0 .. N - 1),
         Draw_Slots (0 .. N - 1), Table (0 .. Last_Of (Cap.Meetings)), List_A (0 .. N - 1), Parent (0 .. N - 1),
         List_B (0 .. N - 1), Sort_Key (0 .. N - 1), Draws (0 .. Last_Of (Cap.Draws)), Draw_Count, Ok);
      if not Ok then
         State := Full_State;
         return;
      end if;
      Made (Slot (T_Draw)) := U64 (Draw_Count);
      Lw.Controls.Build
        (Records (0 .. Top (Counts, T_Record)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. N - 1),
         Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1), Key (0 .. N - 1),
         Order (0 .. N - 1), Controls (0 .. N - 1), Items (0 .. Last_Of (Cap.Items)), Typed (0 .. N - 1), C);
      if C.Failed then
         State := Full_State;
         return;
      end if;
      Shift_Items (Controls (0 .. C.Rows - 1), Counts (Slot (T_Derived_Text)));
      Lw.Pane_Links.Pane_Terminals
        (Sections (0 .. Top (Counts, T_Section)), Pool (0 .. Last_Of (Counts (Pool_Slot))), Objects (0 .. N - 1),
         Facts (0 .. N - 1), Type_Rows (0 .. Top (Counts, T_Type)), Pools (0 .. Top (Counts, T_Type_Pool)),
         Word_Rows (0 .. Top (Counts, T_Word)), Type_Refs (0 .. Top (Counts, T_Type_Ref)),
         Blocks (0 .. Top (Counts, T_Number_Block)), Typed (0 .. C.Typed - 1), Controls (0 .. C.Rows - 1),
         Data_Items (0 .. N - 1), Bound (0 .. N - 1));
      Lw.Pane_Links.Diagram_Terminals
        (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Slots (0 .. N - 1), Node_Rows (0 .. S.Nodes - 1),
         Controls (0 .. C.Rows - 1));
      Lw.Pane_Links.Pane_Slots
        (Sections (0 .. Top (Counts, T_Section)), Type_Rows (0 .. Top (Counts, T_Type)),
         Pools (0 .. Top (Counts, T_Type_Pool)), Word_Rows (0 .. Top (Counts, T_Word)),
         Type_Refs (0 .. Top (Counts, T_Type_Ref)), Controls (0 .. C.Rows - 1), Pane_Slots (0 .. Last_Of (Cap.Slots)),
         Slot_Count, Slots_Full);
      if Slots_Full then
         State := Full_State;
         return;
      end if;
      Made (Slot (T_Control)) := U64 (C.Rows);
      Made (Slot (T_Pane_Slot)) := U64 (Slot_Count);
      Made (Slot (T_Node)) := U64 (S.Nodes);
      Made (Slot (T_Terminal)) := U64 (Terminals);
      Made (Slot (T_Wire)) := U64 (W.Wires);
      Made (Slot (T_Wire_End)) := U64 (W.Ends);
      Made (Slot (T_Wire_Segment)) := U64 (W.Segments);
      State := Valid_State;
   end Graph;

end Lw.Diagram_Calls;
