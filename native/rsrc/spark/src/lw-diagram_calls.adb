with Lw.Rows;  use Lw.Rows;
with Lw.Graph_Context;
with Lw.Graph_Refs;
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

   subtype Row_Count is Big range 0 .. Last + 1;

   type Size_Array is array (Big range 0 .. Pool_Slot) of Row_Count;

   type Cap_Sizes is record
      Pairs      : Row_Count;
      Path_Nodes : Row_Count;
      Meetings   : Row_Count;
      Segments   : Row_Count;
      Items      : Row_Count;
      Slots      : Row_Count;
      Draws      : Row_Count;
   end record;

   type Stage_Result is (Stage_Done, Stage_Full, Stage_Invalid);

   function Code (R : Stage_Result) return U32 is
     (case R is when Stage_Done => Valid_State, when Stage_Full => Full_State, when Stage_Invalid => Invalid_State);

   function Counted (Count : U64) return Boolean is (Count <= U32_Last);

   function Count_Of (Count : U64) return Row_Count is (if Count <= U32_Last then Big (Count) else 0);

   function All_Counted (Counts : Count_Slots) return Boolean is (for all C of Counts => Counted (C));

   function Sizes_Of (Counts : Count_Slots) return Size_Array is
      Z : Size_Array;
   begin
      for K in Z'Range loop
         Z (K) := Count_Of (Counts (K));
      end loop;
      return Z;
   end Sizes_Of;

   function Caps_Of (Cap : Caps) return Cap_Sizes is
     ((Pairs      => Count_Of (Cap.Pairs),
       Path_Nodes => Count_Of (Cap.Path_Nodes),
       Meetings   => Count_Of (Cap.Meetings),
       Segments   => Count_Of (Cap.Segments),
       Items      => Count_Of (Cap.Items),
       Slots      => Count_Of (Cap.Slots),
       Draws      => Count_Of (Cap.Draws)));

   function Size (Z : Size_Array; T : Table_Id) return Row_Count is (Z (Table_Id'Pos (T)));

   function Top (Z : Size_Array; T : Table_Id) return Big is (Size (Z, T) - 1);

   function Pool_Top (Z : Size_Array) return Big is (Z (Pool_Slot) - 1);

   procedure Shift_Items (Controls : in out Control_Row_Array; Base : Row_Count) with
     Pre => Base <= U32_Last
   is
   begin
      for K in Controls'Range loop
         if Big (Controls (K).Items_First) + Base <= U32_Last then
            Controls (K).Items_First := Controls (K).Items_First + U32 (Base);
         end if;
      end loop;
   end Shift_Items;

   First_Cap : constant := 1024;
   Growth : constant := 2;

   function Grown (C : U64) return U64 is (if C <= U32_Last / Growth then C * Growth else C);

   procedure First_Caps (Objects : U64; Cap : out Caps) is
   begin
      Cap := (Pairs => U64'Max (Objects, 1), Path_Nodes => First_Cap, Meetings => First_Cap, Segments => First_Cap,
              Items => First_Cap, Slots => First_Cap, Draws => First_Cap);
   end First_Caps;

   procedure Grow_Caps (Cap : in out Caps; Ok : out U32) is
   begin
      Ok :=
        (if Cap.Pairs <= U32_Last / Growth and then Cap.Path_Nodes <= U32_Last / Growth
           and then Cap.Meetings <= U32_Last / Growth and then Cap.Segments <= U32_Last / Growth
           and then Cap.Items <= U32_Last / Growth and then Cap.Slots <= U32_Last / Growth
           and then Cap.Draws <= U32_Last / Growth
         then 1
         else 0);
      Cap := (Pairs => Grown (Cap.Pairs), Path_Nodes => Grown (Cap.Path_Nodes), Meetings => Grown (Cap.Meetings),
              Segments => Grown (Cap.Segments), Items => Grown (Cap.Items), Slots => Grown (Cap.Slots),
              Draws => Grown (Cap.Draws));
   end Grow_Caps;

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
      Sizes (Diagram_Scratch'Pos (Sum_Scratch)) := Sum_Array'Component_Size / 8;
   end Scratch_Sizes;

   function Ready
     (N : Row_Count; N_Refs : Row_Count; Objects : All_Objects; Facts : All_Facts; Ref_Rows : All_Words;
      References : All_References; Key : All_Keys; Order : All_Words) return Boolean
   is (N > 0
       and then Lw.Graph_Refs.Linked
         (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
          Key (0 .. N - 1), Order (0 .. N - 1)));

   procedure Empty_Graph
     (Z          : Size_Array;
      C          : Cap_Sizes;
      Sections   : All_Sections;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Type_Refs  : All_Type_Refs;
      Controls   : All_Controls;
      Pane_Slots : in out All_Pane_Slots;
      Made       : in out Count_Slots;
      Result     : out Stage_Result)
   with
     Pre => Size (Z, T_Object) = 0
   is
      Slot_Count : Length;
      Slots_Full : Boolean;
   begin
      Made (Table_Id'Pos (T_Node)) := 0;
      Made (Table_Id'Pos (T_Terminal)) := 0;
      Made (Table_Id'Pos (T_Wire)) := 0;
      Made (Table_Id'Pos (T_Wire_End)) := 0;
      Made (Table_Id'Pos (T_Wire_Segment)) := 0;
      Made (Table_Id'Pos (T_Control)) := 0;
      Made (Table_Id'Pos (T_Draw)) := 0;
      Lw.Pane_Links.Pane_Slots
        (Sections (0 .. Top (Z, T_Section)), Type_Rows (0 .. Top (Z, T_Type)), Pools (0 .. Top (Z, T_Type_Pool)),
         Word_Rows (0 .. Top (Z, T_Word)), Type_Refs (0 .. Top (Z, T_Type_Ref)), Controls (0 .. -1),
         Pane_Slots (0 .. C.Slots - 1), Slot_Count, Slots_Full);
      if Slots_Full then
         Result := Stage_Full;
         return;
      end if;
      Made (Table_Id'Pos (T_Pane_Slot)) := U64 (Slot_Count);
      Result := Stage_Done;
   end Empty_Graph;

   procedure Context_Stage
     (Z          : Size_Array;
      N          : Row_Count;
      N_Refs     : Row_Count;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Versions   : Lw.Derived_Calls.All_Versions;
      Structs    : All_Structures;
      Frames     : All_Frames;
      Facts      : in out All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Attach_Of  : in out All_Words;
      Dco_Of     : in out All_Words;
      Slots      : in out All_Slots;
      Predates   : out Boolean;
      Ok         : out Boolean)
   with
     Pre  => N > 0,
     Post => (if Ok then Ready (N, N_Refs, Objects, Facts, Ref_Rows, References, Key, Order))
   is
   begin
      Predates := False;
      Lw.Graph_Context.Build
        (Sections (0 .. Top (Z, T_Section)), Heaps (0 .. Top (Z, T_Heap)), Records (0 .. Top (Z, T_Record)),
         Pool (0 .. Pool_Top (Z)), Objects (0 .. N - 1), References (0 .. N_Refs - 1), Facts (0 .. N - 1),
         Ref_Rows (0 .. N_Refs - 1), Scopes (0 .. Top (Z, T_Record)), Key (0 .. N - 1), Order (0 .. N - 1), Ok);
      if not Ok then
         return;
      end if;
      Predates := Lw.Graph_Context.Predates (Sections (0 .. Top (Z, T_Section)), Versions (0 .. Top (Z, T_Version)));
      Lw.Attach.Build
        (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Attach_Of (0 .. N - 1), Dco_Of (0 .. N - 1));
      Lw.Node_Links.Index_Slots
        (Objects (0 .. N - 1), Structs (0 .. Top (Z, T_Structure)), Frames (0 .. Top (Z, T_Frame)), Slots (0 .. N - 1));
   end Context_Stage;

   procedure Node_Stage
     (Z          : Size_Array;
      N          : Row_Count;
      N_Refs     : Row_Count;
      C          : Cap_Sizes;
      Sections   : All_Sections;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Type_Rows  : All_Types;
      Images     : All_Images;
      Link_Lists : All_Link_Lists;
      Links      : All_Links;
      Link_Parts : All_Link_Parts;
      Texts      : All_Text_Rows;
      Structs    : All_Structures;
      Frames     : All_Frames;
      Paths_Of   : All_Node_Paths;
      Facts      : All_Facts;
      Ref_Rows   : All_Words;
      Key        : All_Keys;
      Order      : All_Words;
      Attach_Of  : All_Words;
      Predates   : Boolean;
      Slots      : in out All_Slots;
      List_A     : in out All_Words;
      List_B     : in out All_Words;
      Pend       : in out All_Pending;
      Pairs      : in out All_Pairs;
      Node_Rows  : in out All_Nodes;
      Terms      : in out All_Terminals;
      Nodes      : out Length;
      Terminals  : out Length;
      Result     : out Stage_Result)
   with
     Pre  => Ready (N, N_Refs, Objects, Facts, Ref_Rows, References, Key, Order),
     Post => Nodes <= N and then Terminals <= N
   is
      S      : Lw.Node_Build.Build_State;
      Ok     : Boolean;
   begin
      Nodes := 0;
      Terminals := 0;
      Lw.Node_Build.Build
        (Sections (0 .. Top (Z, T_Section)), Images (0 .. Top (Z, T_Image)), Link_Lists (0 .. Top (Z, T_Link_List)),
         Links (0 .. Top (Z, T_Link)), Link_Parts (0 .. Top (Z, T_Link_Part)), Texts (0 .. Top (Z, T_Text)),
         Records (0 .. Top (Z, T_Record)), Pool (0 .. Pool_Top (Z)), Objects (0 .. N - 1), Facts (0 .. N - 1),
         Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1), Key (0 .. N - 1), Order (0 .. N - 1),
         Structs (0 .. Top (Z, T_Structure)), Frames (0 .. Top (Z, T_Frame)), Paths_Of (0 .. N - 1), Slots (0 .. N - 1),
         List_A (0 .. N - 1), List_B (0 .. N - 1), Node_Rows (0 .. N - 1), Pend (0 .. N - 1), Pairs (0 .. C.Pairs - 1),
         S);
      if S.Failed then
         Result := Stage_Full;
         return;
      end if;
      Lw.Node_Emit.Emit
        (Pool (0 .. Pool_Top (Z)), Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1),
         References (0 .. N_Refs - 1), Key (0 .. N - 1), Order (0 .. N - 1), Type_Rows (0 .. Top (Z, T_Type)),
         Frames (0 .. Top (Z, T_Frame)), Predates, Attach_Of (0 .. N - 1), Slots (0 .. N - 1),
         Node_Rows (0 .. S.Nodes - 1), Pend (0 .. S.Pending - 1), Pairs (0 .. S.Pairs - 1), Terms (0 .. N - 1), Terminals,
         Ok);
      if not Ok then
         Terminals := 0;
         Result := Stage_Invalid;
         return;
      end if;
      Lw.Node_Links.Wire_Terminals
        (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Slots (0 .. N - 1), Terms (0 .. Terminals - 1));
      Lw.Node_Links.Panel_Controls
        (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Slots (0 .. N - 1), Node_Rows (0 .. S.Nodes - 1));
      Nodes := S.Nodes;
      Result := Stage_Done;
   end Node_Stage;

   procedure Wire_Stage
     (Z          : Size_Array;
      N          : Row_Count;
      N_Refs     : Row_Count;
      C          : Cap_Sizes;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Texts      : All_Text_Rows;
      Facts      : All_Facts;
      Ref_Rows   : All_Words;
      Key        : All_Keys;
      Order      : All_Words;
      Attach_Of  : All_Words;
      Dco_Of     : All_Words;
      Predates   : Boolean;
      Slots      : All_Slots;
      Wires      : in out All_Wires;
      Ends       : in out All_Wire_Ends;
      Paths      : in out All_Paths;
      Path_Nodes : in out All_Path_Nodes;
      Wire_Of    : in out All_Words;
      Hidden     : in out All_Flags;
      Sums       : in out All_Sums;
      Visible    : in out All_Flags;
      Drawn      : in out All_Flags;
      Parent     : in out All_Words;
      Table      : in out All_Meetings;
      Cover_L    : in out All_Heap_Items;
      Icon_L     : in out All_Heap_Items;
      Furn_L     : in out All_Heap_Items;
      Shell_L    : in out All_Heap_Items;
      Segs       : in out All_Segments;
      List_A     : in out All_Words;
      List_B     : in out All_Words;
      Draw_Slots : in out All_Draw_Slots;
      Sort_Key   : in out All_Keys;
      Draws      : in out All_Draws;
      W          : out Lw.Wire_Stage.Wire_Counts;
      Draw_Count : out Length;
      Result     : out Stage_Result)
   with
     Pre  => Ready (N, N_Refs, Objects, Facts, Ref_Rows, References, Key, Order),
     Post => W.Wires <= N and then W.Ends <= N_Refs
       and then W.Segments <= C.Segments
   is
      Ok     : Boolean;
   begin
      Draw_Count := 0;
      Lw.Wire_Stage.Run
        (Records (0 .. Top (Z, T_Record)), Pool (0 .. Pool_Top (Z)), Objects (0 .. N - 1), Facts (0 .. N - 1),
         Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1), Key (0 .. N - 1), Order (0 .. N - 1),
         Type_Rows (0 .. Top (Z, T_Type)), Pools (0 .. Top (Z, T_Type_Pool)), Word_Rows (0 .. Top (Z, T_Word)),
         Texts (0 .. Top (Z, T_Text)), Attach_Of (0 .. N - 1), Predates, Slots (0 .. N - 1), Wires (0 .. N - 1),
         Ends (0 .. N_Refs - 1), Paths (0 .. N - 1), Path_Nodes (0 .. C.Path_Nodes - 1), Wire_Of (0 .. N - 1),
         Hidden (0 .. N - 1), Sums (0 .. N - 1), Visible (0 .. N - 1), Drawn (0 .. N - 1), Parent (0 .. N - 1),
         Table (0 .. C.Meetings - 1), Cover_L (0 .. N - 1), Icon_L (0 .. N - 1), Furn_L (0 .. N - 1),
         Shell_L (0 .. N - 1), Segs (0 .. C.Segments - 1), W);
      if W.Full then
         Result := Stage_Full;
         return;
      end if;
      if W.Failed then
         Result := Stage_Invalid;
         return;
      end if;
      Lw.Draw_Marks.Prepare
        (Pool (0 .. Pool_Top (Z)), Objects (0 .. N - 1), Facts (0 .. N - 1), Attach_Of (0 .. N - 1),
         Dco_Of (0 .. N - 1), Predates, Hidden (0 .. N - 1), Wires (0 .. W.Wires - 1), Ends (0 .. W.Ends - 1),
         Visible (0 .. W.Wires - 1), Draw_Slots (0 .. N - 1), Table (0 .. C.Meetings - 1), Ok);
      if not Ok then
         Result := Stage_Full;
         return;
      end if;
      Lw.Draw_Paint.Paint
        (Pool (0 .. Pool_Top (Z)), Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1),
         References (0 .. N_Refs - 1), Key (0 .. N - 1), Order (0 .. N - 1), Attach_Of (0 .. N - 1), Predates,
         Wires (0 .. W.Wires - 1), Ends (0 .. W.Ends - 1), Visible (0 .. W.Wires - 1), Wire_Of (0 .. N - 1),
         Draw_Slots (0 .. N - 1), Table (0 .. C.Meetings - 1), List_A (0 .. N - 1), Parent (0 .. N - 1),
         List_B (0 .. N - 1), Sort_Key (0 .. N - 1), Draws (0 .. C.Draws - 1), Draw_Count, Ok);
      Result := (if Ok then Stage_Done else Stage_Full);
   end Wire_Stage;

   procedure Pane_Stage
     (Z          : Size_Array;
      N          : Row_Count;
      N_Refs     : Row_Count;
      C          : Cap_Sizes;
      Sections   : All_Sections;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Type_Refs  : All_Type_Refs;
      Blocks     : All_Number_Blocks;
      Facts      : All_Facts;
      Ref_Rows   : All_Words;
      Key        : All_Keys;
      Order      : All_Words;
      Slots      : All_Slots;
      Node_Rows  : All_Nodes;
      Nodes      : Length;
      Rows       : Length;
      Typed_Rows : Length;
      Typed      : All_Words;
      Controls   : in out All_Controls;
      Data_Items : in out All_Words;
      Bound      : in out All_Words;
      Pane_Slots : in out All_Pane_Slots;
      Slot_Count : out Length;
      Full       : out Boolean)
   with
     Pre => Ready (N, N_Refs, Objects, Facts, Ref_Rows, References, Key, Order) and then Nodes <= N
       and then Typed_Rows <= N
   is
   begin
      Lw.Pane_Links.Pane_Terminals
        (Sections (0 .. Top (Z, T_Section)), Pool (0 .. Pool_Top (Z)), Objects (0 .. N - 1), Facts (0 .. N - 1),
         Type_Rows (0 .. Top (Z, T_Type)), Pools (0 .. Top (Z, T_Type_Pool)), Word_Rows (0 .. Top (Z, T_Word)),
         Type_Refs (0 .. Top (Z, T_Type_Ref)), Blocks (0 .. Top (Z, T_Number_Block)), Typed (0 .. Typed_Rows - 1),
         Controls (0 .. Rows - 1), Data_Items (0 .. N - 1), Bound (0 .. N - 1));
      Lw.Pane_Links.Diagram_Terminals
        (Objects (0 .. N - 1), Facts (0 .. N - 1), Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1),
         Key (0 .. N - 1), Order (0 .. N - 1), Slots (0 .. N - 1), Node_Rows (0 .. Nodes - 1), Controls (0 .. Rows - 1));
      Lw.Pane_Links.Pane_Slots
        (Sections (0 .. Top (Z, T_Section)), Type_Rows (0 .. Top (Z, T_Type)), Pools (0 .. Top (Z, T_Type_Pool)),
         Word_Rows (0 .. Top (Z, T_Word)), Type_Refs (0 .. Top (Z, T_Type_Ref)), Controls (0 .. Rows - 1),
         Pane_Slots (0 .. C.Slots - 1), Slot_Count, Full);
   end Pane_Stage;

   procedure Control_Stage
     (Z          : Size_Array;
      N          : Row_Count;
      N_Refs     : Row_Count;
      C          : Cap_Sizes;
      Sections   : All_Sections;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : All_Objects;
      References : All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Type_Refs  : All_Type_Refs;
      Blocks     : All_Number_Blocks;
      Facts      : All_Facts;
      Ref_Rows   : All_Words;
      Key        : All_Keys;
      Order      : All_Words;
      Slots      : All_Slots;
      Node_Rows  : All_Nodes;
      Nodes      : Length;
      Controls   : in out All_Controls;
      Items      : in out All_Text_Rows;
      Typed      : in out All_Words;
      Data_Items : in out All_Words;
      Bound      : in out All_Words;
      Pane_Slots : in out All_Pane_Slots;
      Rows       : out Length;
      Slot_Count : out Length;
      Result     : out Stage_Result)
   with
     Pre => Ready (N, N_Refs, Objects, Facts, Ref_Rows, References, Key, Order) and then Nodes <= N
   is
      K      : Lw.Controls.Control_Counts;
      Full   : Boolean;
   begin
      Rows := 0;
      Slot_Count := 0;
      Lw.Controls.Build
        (Records (0 .. Top (Z, T_Record)), Pool (0 .. Pool_Top (Z)), Objects (0 .. N - 1), Facts (0 .. N - 1),
         Ref_Rows (0 .. N_Refs - 1), References (0 .. N_Refs - 1), Key (0 .. N - 1), Order (0 .. N - 1),
         Controls (0 .. N - 1), Items (0 .. C.Items - 1), Typed (0 .. N - 1), K);
      if K.Failed then
         Result := Stage_Full;
         return;
      end if;
      Shift_Items (Controls (0 .. K.Rows - 1), Size (Z, T_Derived_Text));
      Pane_Stage
        (Z, N, N_Refs, C, Sections, Pool, Objects, References, Type_Rows, Word_Rows, Pools, Type_Refs, Blocks, Facts,
         Ref_Rows, Key, Order, Slots, Node_Rows, Nodes, K.Rows, K.Typed, Typed, Controls, Data_Items, Bound, Pane_Slots,
         Slot_Count, Full);
      if Full then
         Result := Stage_Full;
         return;
      end if;
      Rows := K.Rows;
      Result := Stage_Done;
   end Control_Stage;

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
      Sums       : in out All_Sums;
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
      Z          : constant Size_Array := Sizes_Of (Counts);
      C          : constant Cap_Sizes := Caps_Of (Cap);
      N          : constant Row_Count := Size (Z, T_Object);
      N_Refs     : constant Row_Count := Size (Z, T_Reference);
      Ok         : Boolean;
      Predates   : Boolean;
      Result     : Stage_Result;
      Nodes      : Length;
      Terminals  : Length;
      W          : Lw.Wire_Stage.Wire_Counts;
      Draw_Count : Length;
      Rows       : Length;
      Slot_Count : Length;
   begin
      State := Invalid_State;
      if not All_Counted (Counts) or else not Counted (Cap.Pairs) or else not Counted (Cap.Path_Nodes)
        or else not Counted (Cap.Meetings) or else not Counted (Cap.Segments) or else not Counted (Cap.Items)
        or else not Counted (Cap.Slots) or else not Counted (Cap.Draws)
      then
         return;
      end if;
      if N = 0 then
         Empty_Graph (Z, C, Sections, Type_Rows, Word_Rows, Pools, Type_Refs, Controls, Pane_Slots, Made, Result);
         State := Code (Result);
         return;
      end if;
      Context_Stage
        (Z, N, N_Refs, Sections, Heaps, Records, Pool, Objects, References, Versions, Structs, Frames, Facts, Ref_Rows, Scopes, Key,
         Order, Attach_Of, Dco_Of, Slots, Predates, Ok);
      if not Ok then
         return;
      end if;
      Node_Stage
        (Z, N, N_Refs, C, Sections, Records, Pool, Objects, References, Type_Rows, Images, Link_Lists, Links, Link_Parts, Texts,
         Structs, Frames, Paths_Of, Facts, Ref_Rows, Key, Order, Attach_Of, Predates, Slots, List_A, List_B, Pend, Pairs,
         Node_Rows, Terms, Nodes, Terminals, Result);
      if Result /= Stage_Done then
         State := Code (Result);
         return;
      end if;
      Wire_Stage
        (Z, N, N_Refs, C, Records, Pool, Objects, References, Type_Rows, Word_Rows, Pools, Texts, Facts, Ref_Rows, Key, Order,
         Attach_Of, Dco_Of, Predates, Slots, Wires, Ends, Paths, Path_Nodes, Wire_Of, Hidden, Sums, Visible, Drawn,
         Parent, Table, Cover_L, Icon_L, Furn_L, Shell_L, Segs, List_A, List_B, Draw_Slots, Sort_Key, Draws, W,
         Draw_Count, Result);
      if Result /= Stage_Done then
         State := Code (Result);
         return;
      end if;
      Made (Table_Id'Pos (T_Draw)) := U64 (Draw_Count);
      Control_Stage
        (Z, N, N_Refs, C, Sections, Records, Pool, Objects, References, Type_Rows, Word_Rows, Pools, Type_Refs, Blocks, Facts,
         Ref_Rows, Key, Order, Slots, Node_Rows, Nodes, Controls, Items, Typed, Data_Items, Bound, Pane_Slots, Rows,
         Slot_Count, Result);
      if Result /= Stage_Done then
         State := Code (Result);
         return;
      end if;
      Made (Table_Id'Pos (T_Control)) := U64 (Rows);
      Made (Table_Id'Pos (T_Pane_Slot)) := U64 (Slot_Count);
      Made (Table_Id'Pos (T_Node)) := U64 (Nodes);
      Made (Table_Id'Pos (T_Terminal)) := U64 (Terminals);
      Made (Table_Id'Pos (T_Wire)) := U64 (W.Wires);
      Made (Table_Id'Pos (T_Wire_End)) := U64 (W.Ends);
      Made (Table_Id'Pos (T_Wire_Segment)) := U64 (W.Segments);
      State := Valid_State;
   end Graph;

end Lw.Diagram_Calls;
