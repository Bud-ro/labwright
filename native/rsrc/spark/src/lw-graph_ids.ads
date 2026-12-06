package Lw.Graph_Ids with
  Pure
is

   type Graph_Class is
     (Chrome_Part, Text_Label, Control_Part, Terminal_Cluster, Item_List, Dco, Constant_Node, Terminal_Holder,
      Panel_Terminal, Signal, Frame, Wire, For_Loop, While_Loop, Loop_Tunnel, Tunnel_Indexer, Iteration, Conditional,
      Count, Left_Shift_Register, Right_Shift_Register, Stacked_Sequence, Sequence_Tunnel, Sequence_Local,
      Case_Structure, Case_Tunnel, Case_Selector, Primitive, Sub_Vi_Call, Static_Vi_Reference, Bundle,
      Bundle_Terminal, Build_Array, Concatenate_Strings, Index_Array, Boolean_Control, Numeric, String_Control,
      Array_Control, Cluster_Control, Refnum, Color_Box, Enum_Ring, Path_Control, By_Name_Terminal, Type_Definition,
      Connector_Terminal, Call_Library, Compound_Arithmetic, Root, Property_Node, Format_Into_String, Io_Name,
      Case_Selector_Label, Replace_Array_Subset, Variant, Polymorphic_Vi_Call, Flat_Sequence, Sequence_Frame_Tunnel,
      Disable_Structure, Disable_Tunnel, Event_Structure, Numeric_Display, Polymorphic_Selector, Timed_Loop,
      Strict_Static_Vi_Reference, Class_Method_Call, Xnode, Object_Refnum, Pane, Sequence_Frame,
      Class_Method_Call_Alt, Math_Script, In_Place, In_Place_Tunnel, In_Place_Array_Node, In_Place_Cluster_Node,
      In_Place_Border_Node, In_Place_Node, Merge_Errors, Tunnel_Condition, Attachment_Arrow);

   function Class_Value (K : Graph_Class) return U16 is
     (case K is
        when Chrome_Part => 16#09#,
        when Text_Label => 16#0a#,
        when Control_Part => 16#0b#,
        when Terminal_Cluster => 16#0c#,
        when Item_List => 16#0d#,
        when Dco => 16#12#,
        when Constant_Node => 16#13#,
        when Terminal_Holder => 16#15#,
        when Panel_Terminal => 16#16#,
        when Signal => 16#17#,
        when Frame => 16#1b#,
        when Wire => 16#1d#,
        when For_Loop => 16#20#,
        when While_Loop => 16#21#,
        when Loop_Tunnel => 16#22#,
        when Tunnel_Indexer => 16#23#,
        when Iteration => 16#24#,
        when Conditional => 16#25#,
        when Count => 16#26#,
        when Left_Shift_Register => 16#27#,
        when Right_Shift_Register => 16#28#,
        when Stacked_Sequence => 16#29#,
        when Sequence_Tunnel => 16#2a#,
        when Sequence_Local => 16#2b#,
        when Case_Structure => 16#2c#,
        when Case_Tunnel => 16#2d#,
        when Case_Selector => 16#2e#,
        when Primitive => 16#2f#,
        when Sub_Vi_Call => 16#31#,
        when Static_Vi_Reference => 16#32#,
        when Bundle => 16#34#,
        when Bundle_Terminal => 16#35#,
        when Build_Array => 16#3a#,
        when Concatenate_Strings => 16#3e#,
        when Index_Array => 16#44#,
        when Boolean_Control => 16#4f#,
        when Numeric => 16#50#,
        when String_Control => 16#51#,
        when Array_Control => 16#52#,
        when Cluster_Control => 16#53#,
        when Refnum => 16#55#,
        when Color_Box => 16#56#,
        when Enum_Ring => 16#57#,
        when Path_Control => 16#5b#,
        when By_Name_Terminal => 16#62#,
        when Type_Definition => 16#64#,
        when Connector_Terminal => 16#68#,
        when Call_Library => 16#6a#,
        when Compound_Arithmetic => 16#6c#,
        when Root => 16#7e#,
        when Property_Node => 16#8c#,
        when Format_Into_String => 16#93#,
        when Io_Name => 16#94#,
        when Case_Selector_Label => 16#95#,
        when Replace_Array_Subset => 16#b9#,
        when Variant => 16#c2#,
        when Polymorphic_Vi_Call => 16#c5#,
        when Flat_Sequence => 16#ca#,
        when Sequence_Frame_Tunnel => 16#cb#,
        when Disable_Structure => 16#cd#,
        when Disable_Tunnel => 16#ce#,
        when Event_Structure => 16#d5#,
        when Numeric_Display => 16#e0#,
        when Polymorphic_Selector => 16#e5#,
        when Timed_Loop => 16#fb#,
        when Strict_Static_Vi_Reference => 16#103#,
        when Class_Method_Call => 16#104#,
        when Xnode => 16#105#,
        when Object_Refnum => 16#10c#,
        when Pane => 16#11c#,
        when Sequence_Frame => 16#121#,
        when Class_Method_Call_Alt => 16#124#,
        when Math_Script => 16#12a#,
        when In_Place => 16#14d#,
        when In_Place_Tunnel => 16#14e#,
        when In_Place_Array_Node => 16#14f#,
        when In_Place_Cluster_Node => 16#150#,
        when In_Place_Border_Node => 16#152#,
        when In_Place_Node => 16#153#,
        when Merge_Errors => 16#172#,
        when Tunnel_Condition => 16#176#,
        when Attachment_Arrow => 16#177#);

   function Of_Class (Code : U16; C : Graph_Class) return Boolean is (Code = Class_Value (C));

   type Graph_Attribute is
     (Array_Element_Value, Con_Num, D_Idx, Format_Style, Image_Res_Id, Last_Signal_Kind, Prim_Res_Id, Term_Bmps,
      Term_Bounds, Type_Desc_Index, Wire_Table, Std_Num_Min, Std_Num_Max, Select_Default_Case, Const_Value,
      Range_Low, Range_High, Range_Low_Bound, Range_High_Bound, Range_Frame);

   function Attribute_Value (K : Graph_Attribute) return U16 is
     (case K is
        when Array_Element_Value => 16#019#,
        when Con_Num => 16#044#,
        when D_Idx => 16#04d#,
        when Format_Style => 16#074#,
        when Image_Res_Id => 16#08d#,
        when Last_Signal_Kind => 16#09f#,
        when Prim_Res_Id => 16#0ea#,
        when Term_Bmps => 16#128#,
        when Term_Bounds => 16#129#,
        when Type_Desc_Index => 16#13a#,
        when Wire_Table => 16#1e7#,
        when Std_Num_Min => 16#220#,
        when Std_Num_Max => 16#221#,
        when Select_Default_Case => 16#254#,
        when Const_Value => 16#26c#,
        when Range_Low => 16#01f#,
        when Range_High => 16#020#,
        when Range_Low_Bound => 16#021#,
        when Range_High_Bound => 16#022#,
        when Range_Frame => 16#023#);

   function Of_Attribute (Id : U16; A : Graph_Attribute) return Boolean is (Id = Attribute_Value (A));

   type Graph_Group is (Selector_Ranges, Selector_Ranges_Alt, Selector_Strings, Array_Index, Entry_List);

   function Group_Value (K : Graph_Group) return U8 is
     (case K is
        when Selector_Ranges => 16#56#,
        when Selector_Ranges_Alt => 16#57#,
        when Selector_Strings => 16#58#,
        when Array_Index => 16#15#,
        when Entry_List => 16#19#);

   function Of_Group (Id_Byte : U8; G : Graph_Group) return Boolean is (Id_Byte = Group_Value (G));

   type Ref_Kind is (Child_Ref, Dco_Ref, Ddo_Ref, Attached_Object_Ref, Attachment_Ref);

   function Ref_Value (K : Ref_Kind) return U32 is
     (case K is
        when Child_Ref => 16#019#,
        when Dco_Ref => 16#04f#,
        when Ddo_Ref => 16#053#,
        when Attached_Object_Ref => 16#289#,
        when Attachment_Ref => 16#28a#);

   type Graph_Flag is
     (Sink, Input, Indicator, Glyph_Hidden, Tunnel_Hollow, Label_Hidden, Label_No_Backing, Read_Lines,
      Convert_Legacy, Stop_If_True, In_Place_Left);

   function Flag_Value (K : Graph_Flag) return U32 is
     (case K is
        when Sink => 16#8000#,
        when Input => 16#4000#,
        when Indicator => 16#1#,
        when Glyph_Hidden => 16#80_0000#,
        when Tunnel_Hollow => 16#100_0000#,
        when Label_Hidden => 16#08#,
        when Label_No_Backing => 16#800#,
        when Read_Lines => 16#400_0000#,
        when Convert_Legacy => 16#40_0000#,
        when Stop_If_True => 16#1_0000#,
        when In_Place_Left => 16#1_0000#);

   function Has (Flags : U32; F : Graph_Flag) return Boolean is ((Flags and Flag_Value (F)) /= 0);

   Tunnel_Centre_Dot : constant U32 := 16#30_0000#;
   In_Place_Kind_Mask : constant U32 := 16#e0_0000#;
   In_Place_Array_Bits : constant U32 := 16#80_0000#;

   type Graph_Role is
     (Unknown_Role, Root_Role, Structure_Role, Frame_Role, Node_Role, Terminal_Role, Terminal_Cluster_Role,
      Wire_Role, Decoration_Role, Pane_Role, Container_Role, Control_Role, Part_Role);

   function Code (R : Graph_Role) return U8 is (U8 (Graph_Role'Pos (R)));

   type Graph_Heap is (Diagram_Heap, Panel_Heap);

   function Code (H : Graph_Heap) return U8 is (U8 (Graph_Heap'Pos (H)));

   Rect_Bytes : constant := 8;
   F64_Bytes : constant := 8;
   Max_Signal_Kind : constant := 16#ffff#;

end Lw.Graph_Ids;
