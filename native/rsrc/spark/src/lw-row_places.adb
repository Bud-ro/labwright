package body Lw.Row_Places is

   type Width is (Byte, Half, Word, Pair);

   type Width_List is array (Natural range <>) of Width;

   function Size_Of (W : Width) return Big is
     (case W is
        when Byte => 1,
        when Half => 2,
        when Word => Word_Size,
        when Pair => Span_Size);

   function Laid (List : Width_List) return Place_Desc is
      D       : Place_Desc := (Count => 0, Items => [others => (0, 0)]);
      At_Byte : Big := 0;
   begin
      for W of List loop
         pragma Loop_Invariant (D.Count < Max_Places and then At_Byte in 0 .. Big (D.Count) * Span_Size);
         D.Items (D.Count) := (At_Byte, Size_Of (W));
         At_Byte := At_Byte + Size_Of (W);
         D.Count := D.Count + 1;
         exit when D.Count = Max_Places;
      end loop;
      return D;
   end Laid;

   function Places (T : Table_Id) return Place_Desc is
     (case T is
        when T_Word => Laid ([Word]),
        when T_Text => Laid ([Pair]),
        when T_Data_Space => Laid ([Word, Pair, Pair]),
        when T_Data_Slot => Laid ([Word, Pair, Pair]),
        when T_Link_List => Laid ([Word, Half, Half, Word, Pair, Pair, Pair, Pair]),
        when T_Link => Laid ([Word, Pair]),
        when T_Link_Part => Laid ([Half, Half, Word, Word, Pair, Pair]),
        when T_Text_Block => Laid ([Word, Word, Word, Pair, Pair, Pair, Word, Pair]),
        when T_Number_Block => Laid ([Word, Word, Word, Pair, Pair, Pair]),
        when T_Number_Record => Laid ([Word, Word, Word]),
        when T_Digest => Laid ([Word, Word, Word, Pair, Pair, Pair, Pair]),
        when T_Version => Laid ([Word, Word, Half, Half, Pair, Pair, Pair]),
        when T_Save_Record => Laid ([Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Half, Half, Half,
           Half, Half, Half, Half, Half, Word, Word, Word, Pair, Pair, Pair, Word, Word, Word, Word, Word, Pair, Pair,
           Pair]),
        when T_History => Laid ([Word, Word, Word, Word, Word, Word, Word, Half, Half, Half, Half, Word, Word]),
        when T_Font_Table => Laid ([Word, Half, Half, Half, Half, Pair, Pair]),
        when T_Font => Laid ([Word, Half, Byte, Byte, Half, Half, Half, Half, Pair]),
        when T_Type_Ref => Laid ([Word, Word, Word, Word, Pair]),
        when T_Icon => Laid ([Word, Word, Pair]),
        when T_Image => Laid ([Word, Word, Half, Half, Half, Half, Word, Word, Word, Word, Word, Half, Half, Pair,
           Pair, Pair]),
        when T_Picture => Laid ([Word, Word, Word, Word, Word, Word, Word, Word, Word, Half, Half, Half, Half, Half,
           Half, Pair, Pair]),
        when T_Picture_Chunk => Laid ([Word, Pair]),
        when T_Code => Laid ([Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Pair,
           Pair, Pair, Pair, Pair, Pair]),
        when T_Code_Region => Laid ([Word, Pair, Pair]),
        when T_Code_Import => Laid ([Half, Half, Pair]),
        when T_Code_Fixup => Laid ([Half, Half, Word, Word]),
        when T_Tag_Store => Laid ([Word, Word, Word, Pair, Pair, Pair]),
        when T_Tag_Entry => Laid ([Pair, Pair, Pair]),
        when T_Variant => Laid ([Word, Word, Pair, Pair, Pair, Pair, Pair, Pair]),
        when T_Icon_Edit => Laid ([Pair, Pair, Half, Half, Half, Half, Half, Half, Word, Pair, Pair, Pair, Pair, Pair,
           Pair, Pair]),
        when T_Icon_Layer => Laid ([Pair, Half, Half, Half, Half, Word, Word, Pair, Byte, Byte, Half, Word, Half,
           Half, Half, Half, Half, Half, Word, Word, Pair, Pair, Pair]),
        when T_Print => Laid ([Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Half, Half, Half,
           Half, Half, Half, Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Pair]),
        when T_Metafile => Laid ([Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Word, Half, Half,
           Word, Word, Word, Word, Word, Word, Word, Pair, Pair, Pair]),
        when T_Metafile_Record => Laid ([Word, Pair, Pair, Pair, Pair, Pair]),
        when T_Text_Record => Laid ([Word, Word, Word, Word, Half, Half, Half, Half, Word, Word, Word, Word, Word,
           Word, Word, Word, Word, Word, Word, Word, Word, Pair]),
        when T_C_Heap => Laid ([Word, Pair, Pair, Pair]),
        when T_Directory => Laid ([Word, Word, Word, Word, Word, Pair]),
        when T_Directory_Entry => Laid ([Word, Word, Word, Word, Word, Word, Word, Word, Pair]),
        when others => Laid ([]));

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

   function Field_Value (Image : Row_Image; Ps : Place_Desc; Slot : Natural) return U32 is
   begin
      if Slot < Ps.Count and then Readable (Ps.Items (Slot)) then
         return Get (Image, Ps.Items (Slot));
      end if;
      return 0;
   end Field_Value;

   procedure Set_Field_Value (Image : in out Row_Image; Ps : Place_Desc; Slot : Natural; Value : U32) is
   begin
      if Slot < Ps.Count and then Readable (Ps.Items (Slot)) then
         Set (Image, Ps.Items (Slot), Value);
      end if;
   end Set_Field_Value;

   function Field_Span (Image : Row_Image; Ps : Place_Desc; Slot : Natural) return Span is
   begin
      if Slot < Ps.Count and then Fits (Max_Row, Ps.Items (Slot).Offset, Span_Size) then
         return Get_Span (Image, Ps.Items (Slot).Offset);
      end if;
      return Empty;
   end Field_Span;

   procedure Set_Field_Span (Image : in out Row_Image; Ps : Place_Desc; Slot : Natural; Value : Span) is
   begin
      if Slot < Ps.Count and then Fits (Max_Row, Ps.Items (Slot).Offset, Span_Size) then
         Set_Span (Image, Ps.Items (Slot).Offset, Value);
      end if;
   end Set_Field_Span;

end Lw.Row_Places;
