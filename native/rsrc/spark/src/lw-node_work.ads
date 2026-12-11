package Lw.Node_Work with
  Pure,
  Always_Terminates
is

   type Node_Kind is
     (Other_Node, Primitive_Node, Sub_Vi_Node, Structure_Node, Constant_Kind, Foreign_Call_Node, Panel_Terminal_Node,
      Border_Node, Xnode_Node);

   function Code (K : Node_Kind) return U32 is (U32 (Node_Kind'Pos (K)));

   type Border_Kind is (Other_Border, Array_Element, Cluster_Member);

   function Code (K : Border_Kind) return U32 is (U32 (Border_Kind'Pos (K)));

   type Direction is (Unknown_Direction, Source, Sink);

   function Code (D : Direction) return U8 is (U8 (Direction'Pos (D)));

   type Terminal_Role is
     (Plain, Tunnel, Shift_Left, Shift_Right, Iteration_Role, Count_Role, Loop_Condition, Tunnel_Condition_Role,
      Selector_Role, Sequence_Tunnel_Role, Frame_Tunnel, In_Place_Array, In_Place_Index, In_Place_Element);

   function Code (R : Terminal_Role) return U8 is (U8 (Terminal_Role'Pos (R)));

   No_Role : constant U8 := 16#ff#;

   type Terminal_Flag is (Auto_Index, Has_Attach, Has_Rect, Inverted);

   function Flag (F : Terminal_Flag) return U8 is
     (case F is
        when Auto_Index => 1,
        when Has_Attach => 2,
        when Has_Rect => 4,
        when Inverted => 8);

   type Slot is record
      Node_Of      : U32;
      Terminal_Of  : U32;
      Owner        : U32;
      Border_Of    : U32;
      Anchor_Of    : U32;
      Right_Of     : U32;
      Frame_Of     : U32;
      Structure_Of : U32;
      Control_Of   : U32;
      Role_Of      : U8;
   end record with
     Convention => C;

   Blank_Slot : constant Slot :=
     (Node_Of => None, Terminal_Of => None, Owner => None, Border_Of => None, Anchor_Of => None, Right_Of => None,
      Frame_Of => None, Structure_Of => None, Control_Of => None, Role_Of => No_Role);

   type Slot_Array is array (Index range <>) of Slot;

   type Pending is record
      Node   : U32;
      Holder : U32;
      Role   : U8;
      Flags  : U8;
   end record with
     Convention => C;

   type Pending_Array is array (Index range <>) of Pending;

   type Pair is record
      A : U32;
      B : U32;
   end record with
     Convention => C;

   type Pair_Array is array (Index range <>) of Pair;

end Lw.Node_Work;
