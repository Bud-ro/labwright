with Lw.Octets;
with Lw.Tables;

package Lw.Records with
  Pure,
  Always_Terminates
is

   Min_Body_Length : constant := 6;
   First_Record : constant := 4;

   Lead_Marker : constant U8 := 16#02#;
   Lead_Type_Descriptor : constant U8 := 16#04#;
   Lead_Close_First : constant U8 := 16#08#;
   Lead_Close_Fixed_Last : constant U8 := 16#09#;
   Lead_Close_Last : constant U8 := 16#0b#;
   Lead_Open_First : constant U8 := 16#10#;
   Lead_Header_Last : constant U8 := 16#12#;
   Lead_Open_Last : constant U8 := 16#13#;
   Lead_Ref : constant U8 := 16#14#;
   Lead_Ref_Mask : constant U8 := 16#fc#;
   Lead_Record : constant U8 := 16#c4#;
   Lead_Counted : constant U8 := 16#c5#;
   Lead_Counted_Wide : constant U8 := 16#c6#;
   Lead_Id_Page_Mask : constant U8 := 16#03#;
   Lead_Low_Mask : constant U8 := 16#0f#;
   Lead_High_Shift : constant := 4;

   Attribute_Low_First : constant U8 := 4;
   Attribute_Low_Last : constant U8 := 6;

   High_Flag_Clear : constant U8 := 16#0#;
   High_Open : constant U8 := 16#1#;
   High_U8 : constant U8 := 16#2#;
   High_U16 : constant U8 := 16#4#;
   High_U24 : constant U8 := 16#6#;
   High_U32 : constant U8 := 16#8#;
   High_Counted : constant U8 := 16#c#;
   High_Flag_Set : constant U8 := 16#e#;

   Type_Tag_Short : constant U8 := 16#fb#;
   Type_Tag_Oid : constant U8 := 16#fd#;
   Type_Tag_Long : constant U8 := 16#fe#;

   Escaped_Length : constant U8 := 16#ff#;
   Wide_Bit : constant U8 := 16#80#;
   Marker_Tag : constant U8 := 16#fe#;
   Marker_Length : constant := 7;
   Pair_Length : constant := Tables.Min_Record_Bytes;
   Id_At : constant := 1;
   Length_At : constant := 2;
   Counted_Header_Length : constant := 3;
   Escaped_Length_At : constant := 3;
   Escaped_Header_Length : constant := 5;
   Max_Escaped_Payload : constant := 16#ffff#;
   Max_Record_Length : constant := Escaped_Header_Length + Max_Escaped_Payload;
   Raw_Id_Count : constant := 16#400#;

   Header_Length_Narrow : constant := Tables.Min_Object_Bytes;
   Header_Length_Wide : constant := 13;
   Header_Item_Count_At : constant := 2;
   Header_Item_Count : constant U8 := 2;
   Header_Kind_Tag_At : constant := 3;
   Header_Kind_At : constant := 4;
   Header_Oid_Tag_At : constant := 6;
   Header_Oid_At : constant := 7;
   Header_Wide_Oid_At : constant := 9;

   Reference_Length : constant := 6;
   Reference_Wide_Length : constant := 10;
   Reference_Item_Count_At : constant := 2;
   Reference_Item_Count : constant U8 := 1;
   Reference_Tag_At : constant := 3;
   Reference_Oid_At : constant := 4;
   Reference_Wide_Oid_At : constant := 6;

   List_Count_At : constant := 2;
   List_Tag_At : constant := 3;
   List_Items_At : constant := 4;
   List_Short_Item_Length : constant := 2;
   List_Item_Length : constant := 3;
   List_Wide_Item_Length : constant := 7;

   Rect_Payload_Length : constant := 8;
   Text_Length_Size : constant := 4;
   Min_Constant_Text_Payload : constant := 5;
   Max_Scalar_Text_Length : constant := 2;
   Min_Scalar_Slack : constant := 8;

   Raw_Array_Elem_Value : constant U16 := 16#019#;
   Raw_Cosm_Color_B : constant U16 := 16#021#;
   Raw_Short_Text : constant U16 := 16#022#;
   Raw_Content_Color : constant U16 := 16#024#;
   Raw_Background_Color : constant U16 := 16#028#;
   Raw_Plot_Color : constant U16 := 16#02a#;
   Raw_Border_Color : constant U16 := 16#02b#;
   Raw_Con_Num : constant U16 := 16#044#;
   Raw_D_Idx : constant U16 := 16#04d#;
   Raw_Fg_Color : constant U16 := 16#06f#;
   Raw_Format_Style : constant U16 := 16#074#;
   Raw_Last_Signal_Kind : constant U16 := 16#09f#;
   Raw_Obj_Flags : constant U16 := 16#0cb#;
   Raw_Prim_Res_Id : constant U16 := 16#0ea#;
   Raw_Struct_Color : constant U16 := 16#119#;
   Raw_Term_Bmps : constant U16 := 16#128#;
   Raw_Term_Bounds : constant U16 := 16#129#;
   Raw_Type_Desc_Index : constant U16 := 16#13a#;
   Raw_Total_Bounds : constant U16 := 16#163#;
   Raw_Src_Rect : constant U16 := 16#164#;
   Raw_Compressed_Wire_Table : constant U16 := 16#1e7#;
   Raw_Scale_First : constant U16 := 16#1f5#;
   Raw_Scale_Last : constant U16 := 16#1fa#;
   Raw_Std_Num_Min : constant U16 := 16#220#;
   Raw_Std_Num_Max : constant U16 := 16#221#;
   Raw_Std_Num_Inc : constant U16 := 16#222#;
   Raw_Prop_Item_Name : constant U16 := 16#231#;
   Raw_Select_Default_Case : constant U16 := 16#254#;
   Raw_Const_Value : constant U16 := 16#26c#;
   Raw_Saved_Size : constant U16 := 16#275#;

   Raw_Font_Run_Start : constant U16 := 16#027#;
   Raw_Font_Run_Font_Id : constant U16 := 16#028#;
   Raw_Selector_Low : constant U16 := 16#01f#;
   Raw_Selector_High : constant U16 := 16#020#;
   Raw_Selector_Low_Bound : constant U16 := 16#021#;
   Raw_Selector_High_Bound : constant U16 := 16#022#;
   Raw_Selector_Frame : constant U16 := 16#023#;

   Opcode_Description : constant U8 := 16#19#;
   Opcode_Size : constant U8 := 16#1f#;
   Opcode_Caption : constant U8 := 16#22#;
   Opcode_Plot_Name : constant U8 := 16#27#;
   Opcode_Bounds : constant U8 := 16#2d#;
   Opcode_String_Table : constant U8 := 16#2e#;
   Opcode_Format_String : constant U8 := 16#74#;
   Opcode_Path : constant U8 := 16#a4#;
   Opcode_Symbol_Name : constant U8 := 16#c4#;

   Group_Array_Index : constant U8 := 16#15#;
   Group_Entry : constant U8 := 16#19#;
   Group_Font_Run_List : constant U8 := 16#25#;
   Group_Selector_Range_List : constant U8 := 16#56#;
   Group_Selector_Range_List_Alt : constant U8 := 16#57#;
   Group_Selector_String_Pool : constant U8 := 16#58#;

   Class_Text_Label : constant U16 := 16#000a#;
   Bd_Class_Constant : constant U16 := 16#0013#;
   Bd_Class_Signal : constant U16 := 16#0017#;
   Bd_Class_Stacked_Sequence : constant U16 := 16#0029#;
   Bd_Class_Case_Structure : constant U16 := 16#002c#;
   Bd_Class_Primitive : constant U16 := 16#002f#;
   Bd_Class_Array : constant U16 := 16#0052#;
   Bd_Class_Call_Library : constant U16 := 16#006a#;
   Bd_Class_Disable_Structure : constant U16 := 16#00cd#;
   Bd_Class_Event_Structure : constant U16 := 16#00d5#;
   Fp_Class_Dco : constant U16 := 16#0012#;
   Fp_Class_Numeric : constant U16 := 16#0050#;
   Fp_Class_Enum_Ring : constant U16 := 16#0057#;
   Fp_Class_Graph : constant U16 := 16#005e#;

   Transparent_Word : constant U32 := 16#1#;
   Transparent_Flag : constant U32 := 16#01#;
   Rgb_Mask : constant U32 := 16#ff_ffff#;
   Transparent_Flag_Shift : constant := 24;

   subtype Value_Size is I64 range None .. 4;

   function High_Of (Lead : U8) return U8 is (Shift_Right (Lead, Lead_High_Shift));

   function Low_Of (Lead : U8) return U8 is (Lead and Lead_Low_Mask);

   function Is_Attribute_Low (Low : U8) return Boolean is (Low in Attribute_Low_First .. Attribute_Low_Last);

   function Is_Type_Tag (Value : U8) return Boolean is (Value in Type_Tag_Short | Type_Tag_Long | Type_Tag_Oid);

   function Value_Bytes (High : U8) return Value_Size is
     (case High is
        when High_Flag_Clear | High_Flag_Set => 0,
        when High_U8 => 1,
        when High_U16 => 2,
        when High_U24 => 3,
        when High_U32 => 4,
        when others => None);

   function Raw_Id (Lead : U8; Id : U8) return U16 is
     (Shift_Left (U16 (Lead and Lead_Id_Page_Mask), U8_Bits) or U16 (Id))
   with Post => Raw_Id'Result < Raw_Id_Count;

   function To_I16 (Value : U16) return I16 is
     (if Value >= 2 ** 15 then I16 (I64 (Value) - 2 ** 16) else I16 (Value));

   function To_I32 (Value : U32) return I32 is
     (if Value >= 2 ** 31 then I32 (I64 (Value) - 2 ** 32) else I32 (Value));

   function To_U16 (Value : I16) return U16 is
     (if Value < 0 then U16 (I64 (Value) + 2 ** 16) else U16 (Value));

   function To_U32 (Value : I32) return U32 is
     (if Value < 0 then U32 (I64 (Value) + 2 ** 32) else U32 (Value));

   function Is_Open_Header (A : Bytes; P : Offset; Hi : Offset) return Boolean is
     (Hi - P >= Header_Length_Narrow
      and then A (P) in Lead_Open_First .. Lead_Header_Last
      and then A (P + Header_Item_Count_At) = Header_Item_Count
      and then A (P + Header_Kind_Tag_At) = Type_Tag_Long
      and then A (P + Header_Oid_Tag_At) = Type_Tag_Oid)
   with Pre => P <= Hi and then Hi <= A'Length;

   function Record_Header_Length (A : Bytes; P : Offset) return Offset is
     (if A (P + Length_At) = Escaped_Length then Escaped_Header_Length else Counted_Header_Length)
   with Pre => P <= A'Length and then A'Length - P >= Counted_Header_Length;

   function Is_Scalar_Lead (Lead : U8) return Boolean is
     (Is_Attribute_Low (Low_Of (Lead)) and then High_Of (Lead) in High_U8 | High_U16 | High_U24 | High_U32);

   function Is_Counted_Lead (Lead : U8) return Boolean is (Lead in Lead_Counted | Lead_Counted_Wide);

   function Is_Escaped (A : Bytes; P : Offset) return Boolean is
     (A (P) = Lead_Counted_Wide and then A (P + Length_At) = Escaped_Length)
   with Pre => P <= A'Length and then A'Length - P >= Counted_Header_Length;

   function Has_Counted_Header (A : Bytes; P : Offset; Hi : Offset) return Boolean is
     (Hi - P >= Counted_Header_Length and then (if Is_Escaped (A, P) then Hi - P >= Escaped_Header_Length))
   with Pre => P <= Hi and then Hi <= A'Length;

   function Counted_Header (A : Bytes; P : Offset) return Offset is
     (if Is_Escaped (A, P) then Escaped_Header_Length else Counted_Header_Length)
   with Pre => P <= A'Length and then A'Length - P >= Counted_Header_Length;

   function Counted_Payload (A : Bytes; P : Offset) return Offset is
     (if Is_Escaped (A, P)
      then Offset (Octets.Be16 (A, P + Escaped_Length_At))
      else Offset (A (P + Length_At)))
   with
     Pre =>
       P <= A'Length
       and then A'Length - P >= Counted_Header_Length
       and then (if Is_Escaped (A, P) then A'Length - P >= Escaped_Header_Length);

   function Record_Length (A : Bytes; P : Offset; Hi : Offset) return Offset with
     Pre  => P <= Hi and then Hi <= A'Length,
     Post =>
       (Record_Length'Result = 0
        or else
          (Record_Length'Result in Pair_Length .. Max_Record_Length
           and then P < Hi
           and then
             (if A (P) = Lead_Record
              then Hi - P >= Counted_Header_Length and then Record_Length'Result >= Record_Header_Length (A, P))
           and then (if Is_Open_Header (A, P, Hi) then Record_Length'Result >= Header_Length_Narrow)))
       and then
         (if P < Hi and then Is_Scalar_Lead (A (P))
          then Record_Length'Result = Pair_Length + Value_Bytes (High_Of (A (P))))
       and then
         (if P < Hi and then Is_Counted_Lead (A (P)) and then Has_Counted_Header (A, P, Hi)
          then Record_Length'Result = Counted_Header (A, P) + Counted_Payload (A, P));

   function Header_Length (A : Bytes; P : Offset; Hi : Offset) return Offset with
     Inline,
     Pre  => P < Hi and then Hi <= A'Length,
     Post =>
       (Header_Length'Result in 0 | Header_Length_Narrow | Header_Length_Wide)
       and then Header_Length'Result <= Hi - P
       and then
         (if Header_Length'Result /= 0 and then A (P) in Lead_Open_First .. Lead_Header_Last
          then Is_Open_Header (A, P, Hi));

   type Width is
     (Width_U8, Width_U16, Width_U24, Width_Rgb, Width_Flag, Width_F64, Width_Blob, Width_Rect, Width_Container);

   subtype Scalar_Width is Width range Width_U8 .. Width_Flag;

   function Scalar_Bytes (Kind : Scalar_Width) return Offset is
     (case Kind is
        when Width_Flag => 0,
        when Width_U8 => 1,
        when Width_U16 => 2,
        when Width_U24 => 3,
        when Width_Rgb => 4);

   type Attr is record
      Found       : Boolean;
      Raw         : U16;
      Kind        : Width;
      Has_Int     : Boolean;
      Int         : U32;
      Float_Bits  : U64;
      Top         : I16;
      Left        : I16;
      Bottom      : I16;
      Right       : I16;
      Has_Text    : Boolean;
      Text_At     : Offset;
      Text_Length : Offset;
      Has_Flat    : Boolean;
      Flat_At     : Offset;
      Flat_Length : Offset;
   end record;

   No_Attr : constant Attr :=
     (Found       => False,
      Raw         => 0,
      Kind        => Width_Blob,
      Has_Int     => False,
      Int         => 0,
      Float_Bits  => 0,
      Top         => 0,
      Left        => 0,
      Bottom      => 0,
      Right       => 0,
      Has_Text    => False,
      Text_At     => 0,
      Text_Length => 0,
      Has_Flat    => False,
      Flat_At     => 0,
      Flat_Length => 0);

   function Inside (R : Attr; P : Offset; Hi : Offset) return Boolean is
     ((if R.Has_Flat
       then
         R.Flat_At >= P + Pair_Length
         and then R.Flat_At <= Hi
         and then R.Flat_Length <= Hi - R.Flat_At)
      and then
        (if R.Has_Text
         then
           R.Has_Flat
           and then R.Text_At >= R.Flat_At
           and then R.Text_At <= R.Flat_At + R.Flat_Length
           and then R.Text_Length <= R.Flat_At + R.Flat_Length - R.Text_At)
      and then (if R.Kind in Scalar_Width then R.Has_Int));

   function Decode (A : Bytes; P : Offset; Hi : Offset) return Attr with
     Pre  => P <= Hi and then Hi <= A'Length,
     Post =>
       (if Decode'Result.Found
        then
          Inside (Decode'Result, P, Hi)
          and then
            (if Decode'Result.Has_Flat
             then Decode'Result.Flat_At + Decode'Result.Flat_Length <= P + Record_Length (A, P, Hi)));

   function Has_Rgb (R : Attr) return Boolean is
     (R.Has_Int
      and then R.Kind in Scalar_Width
      and then R.Int /= Transparent_Word
      and then
        not ((R.Int and Rgb_Mask) = 0 and then Shift_Right (R.Int, Transparent_Flag_Shift) = Transparent_Flag));

   function Rgb (R : Attr) return U32 is (R.Int and Rgb_Mask);

   function Signed (Kind : Width; Value : U32) return I32;

end Lw.Records;
