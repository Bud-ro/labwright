package Lw.Heap_Ids with
  Pure
is

   type Class_Code is
     (Chrome, Text_Label, Terminal_Holder, Frame, Primitive, Boolean_Class, Numeric, String_Class, Enum_Ring,
      Path_Class, Connector_Terminal, Tip_Strip, Flat_Sequence, Case_Selector_Label, Pane, Sequence_Frame);

   Class_Value : constant array (Class_Code) of U16 :=
     [Chrome => 16#09#, Text_Label => 16#0a#, Terminal_Holder => 16#15#, Frame => 16#1b#, Primitive => 16#2f#,
      Boolean_Class => 16#4f#, Numeric => 16#50#, String_Class => 16#51#, Enum_Ring => 16#57#, Path_Class => 16#5b#,
      Connector_Terminal => 16#68#, Tip_Strip => 16#c1#, Flat_Sequence => 16#ca#, Case_Selector_Label => 16#95#,
      Pane => 16#11c#, Sequence_Frame => 16#121#];

   function Is_Class (Code : U16; C : Class_Code) return Boolean is (Code = Class_Value (C));

   type Attribute_Id is
     (Background_Color, Content_Color, Short_Text, Label_Mode, Border_Color, Font_Run_Start, Font_Run_Font,
      Fg_Color, Obj_Flags, Prim_Res_Id, Struct_Color, Type_Desc_Index);

   Attribute_Value : constant array (Attribute_Id) of U16 :=
     [Background_Color => 16#28#, Content_Color => 16#24#, Short_Text => 16#22#, Label_Mode => 16#21#,
      Border_Color => 16#2b#, Font_Run_Start => 16#27#, Font_Run_Font => 16#28#, Fg_Color => 16#6f#,
      Obj_Flags => 16#cb#, Prim_Res_Id => 16#ea#, Struct_Color => 16#119#, Type_Desc_Index => 16#13a#];

   function Is_Attribute (Id : U16; A : Attribute_Id) return Boolean is (Id = Attribute_Value (A));

   type Byte_Op is
     (Size_Op, Item_Label_Op, Caption_Op, Description_Op, Plot_Name_Op, Bounds_Op, String_Table_Op, Format_String_Op,
      Path_Op, Method_Name_Op, Symbol_Name_Op);

   Opcode_Value : constant array (Byte_Op) of U8 :=
     [Size_Op => 16#1f#, Item_Label_Op => 16#20#, Caption_Op => 16#22#, Description_Op => 16#19#,
      Plot_Name_Op => 16#27#, Bounds_Op => 16#2d#, String_Table_Op => 16#2e#, Format_String_Op => 16#74#,
      Path_Op => 16#a4#, Method_Name_Op => 16#b6#, Symbol_Name_Op => 16#c4#];

   function Is_Op (Id_Byte : U8; O : Byte_Op) return Boolean is (Id_Byte = Opcode_Value (O));

   Dco_Ref : constant U16 := 16#4f#;

   Entry_Group : constant U8 := 16#19#;
   Font_Run_List : constant U8 := 16#25#;
   Graph_Value_List : constant U16 := 16#28d#;
   Ring_Value_List : constant U16 := 16#1ea#;
   Std_Num_Min_List : constant U16 := 16#220#;
   Std_Num_Inc_List : constant U16 := 16#222#;
   Plot_Image_List  : constant U16 := 16#242#;

   Prim_Res_Bytes : constant := 2;

   type Object_Flag is (Input_Flag, Sink_Flag, Label_Hidden, Label_No_Backing);

   Flag_Value : constant array (Object_Flag) of U32 :=
     [Input_Flag => 16#4000#, Sink_Flag => 16#8000#, Label_Hidden => 16#8#, Label_No_Backing => 16#800#];

   function Has (Flags : U32; F : Object_Flag) return Boolean is ((Flags and Flag_Value (F)) /= 0);

   type Role is
     (Unknown_Role, Root_Role, Structure_Role, Frame_Role, Node_Role, Terminal_Role, Terminal_Cluster_Role,
      Wire_Role, Decoration_Role, Pane_Role, Container_Role, Control_Role, Part_Role);

   function Code (R : Role) return U8 is (U8 (Role'Pos (R)));

   type Heap_Kind is (Diagram, Panel);

   function Code (K : Heap_Kind) return U8 is (U8 (Heap_Kind'Pos (K)));

end Lw.Heap_Ids;
