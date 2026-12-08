package body Lw.Row_Places is

   function Pack (L : Place_List) return Place_Desc is
      D : Place_Desc := (Count => L'Length, Items => [others => (0, 0)]);
   begin
      for I in L'Range loop
         D.Items (I) := L (I);
      end loop;
      return D;
   end Pack;

   function Get (Image : Row_Image; P : Place) return U32 is
      Value : U32 := 0;
   begin
      for I in reverse 0 .. P.Size - 1 loop
         Value := Value * U8_Modulus + U32 (Image (P.Offset + I));
      end loop;
      return Value;
   end Get;

   procedure Set (Image : in out Row_Image; P : Place; Value : U32) is
      Rest : U32 := Value;
   begin
      for I in 0 .. P.Size - 1 loop
         Image (P.Offset + I) := U8 (Rest mod U8_Modulus);
         Rest := Rest / U8_Modulus;
      end loop;
   end Set;

   procedure Set_Span (Image : in out Row_Image; Offset : Big; Value : Span) is
   begin
      Set (Image, Word_At (Offset), Value.First);
      Set (Image, Word_At (Offset + Word_Size), Value.Len);
   end Set_Span;

   function Places (T : Table_Id) return Place_Desc is
   begin
      return
     (case T is
        when T_Word => Pack ([(0, 4)]),
        when T_Text => Pack ([(0, 8)]),
        when T_Data_Space => Pack ([(0, 4), (4, 8), (12, 8)]),
        when T_Data_Slot => Pack ([(0, 4), (4, 8), (12, 8)]),
        when T_Link_List => Pack ([(0, 4), (4, 2), (6, 2), (8, 4), (12, 8), (20, 8), (28, 8), (36, 8)]),
        when T_Link => Pack ([(0, 4), (4, 8)]),
        when T_Link_Part => Pack ([(0, 2), (2, 2), (4, 4), (8, 4), (12, 8), (20, 8)]),
        when T_Text_Block => Pack ([(0, 4), (4, 4), (8, 4), (12, 8), (20, 8), (28, 8), (36, 4), (40, 8)]),
        when T_Number_Block => Pack ([(0, 4), (4, 4), (8, 4), (12, 8), (20, 8), (28, 8)]),
        when T_Number_Record => Pack ([(0, 4), (4, 4), (8, 4)]),
        when T_Digest => Pack ([(0, 4), (4, 4), (8, 4), (12, 8), (20, 8), (28, 8), (36, 8)]),
        when T_Version => Pack ([(0, 4), (4, 4), (8, 2), (10, 2), (12, 8), (20, 8), (28, 8)]),
        when T_Save_Record => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 4), (40, 2), (42, 2),
           (44, 2), (46, 2), (48, 2), (50, 2), (52, 2), (54, 2), (56, 4), (60, 4), (64, 4), (68, 8), (76, 8), (84, 8), (92, 4), (96, 4), (100, 4), (104, 4),
           (108, 4), (112, 8), (120, 8), (128, 8)]),
        when T_History => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 2), (30, 2), (32, 2), (34, 2), (36, 4),
           (40, 4)]),
        when T_Font_Table => Pack ([(0, 4), (4, 2), (6, 2), (8, 2), (10, 2), (12, 8), (20, 8)]),
        when T_Font => Pack ([(0, 4), (4, 2), (6, 1), (7, 1), (8, 2), (10, 2), (12, 2), (14, 2), (16, 8)]),
        when T_Type_Ref => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 8)]),
        when T_Icon => Pack ([(0, 4), (4, 4), (8, 8)]),
        when T_Image => Pack ([(0, 4), (4, 4), (8, 2), (10, 2), (12, 2), (14, 2), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 2),
           (38, 2), (40, 8), (48, 8), (56, 8)]),
        when T_Picture => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 2), (38, 2), (40, 2),
           (42, 2), (44, 2), (46, 2), (48, 8), (56, 8)]),
        when T_Picture_Chunk => Pack ([(0, 4), (4, 8)]),
        when T_Code => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 4), (40, 4), (44, 4),
           (48, 4), (52, 8), (60, 8), (68, 8), (76, 8), (84, 8), (92, 8)]),
        when T_Code_Region => Pack ([(0, 4), (4, 8), (12, 8)]),
        when T_Code_Import => Pack ([(0, 2), (2, 2), (4, 8)]),
        when T_Code_Fixup => Pack ([(0, 2), (2, 2), (4, 4), (8, 4)]),
        when T_Tag_Store => Pack ([(0, 4), (4, 4), (8, 4), (12, 8), (20, 8), (28, 8)]),
        when T_Tag_Entry => Pack ([(0, 8), (8, 8), (16, 8)]),
        when T_Variant => Pack ([(0, 4), (4, 4), (8, 8), (16, 8), (24, 8), (32, 8), (40, 8), (48, 8)]),
        when T_Icon_Edit => Pack ([(0, 8), (8, 8), (16, 2), (18, 2), (20, 2), (22, 2), (24, 2), (26, 2), (28, 4), (32, 8), (40, 8),
           (48, 8), (56, 8), (64, 8), (72, 8), (80, 8)]),
        when T_Icon_Layer => Pack ([(0, 8), (8, 2), (10, 2), (12, 2), (14, 2), (16, 4), (20, 4), (24, 8), (32, 1), (33, 1), (34, 2),
           (36, 4), (40, 2), (42, 2), (44, 2), (46, 2), (48, 2), (50, 2), (52, 4), (56, 4), (60, 8), (68, 8), (76, 8)]),
        when T_Print => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 4), (40, 4), (44, 2),
           (46, 2), (48, 2), (50, 2), (52, 2), (54, 2), (56, 4), (60, 4), (64, 4), (68, 4), (72, 4), (76, 4), (80, 4), (84, 4),
           (88, 4), (92, 4), (96, 8)]),
        when T_Metafile => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 4), (40, 4), (44, 4),
           (48, 2), (50, 2), (52, 4), (56, 4), (60, 4), (64, 4), (68, 4), (72, 4), (76, 4), (80, 8), (88, 8), (96, 8)]),
        when T_Metafile_Record => Pack ([(0, 4), (4, 8), (12, 8), (20, 8), (28, 8)]),
        when T_Text_Record => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 2), (18, 2), (20, 2), (22, 2), (24, 4), (28, 4), (32, 4),
           (36, 4), (40, 4), (44, 4), (48, 4), (52, 4), (56, 4), (60, 4), (64, 4), (68, 4), (72, 4), (76, 8)]),
        when others => Pack ([]));
   end Places;

end Lw.Row_Places;
