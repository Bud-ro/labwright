package body Lw.Store is

   function Load (Store : Bytes; Where : Words; T : Stored; R : Big) return Row_Image is
      Image : Row_Image := Blank;
      Base  : constant Big := Region_Of (Where, T) + R * Row_Size (T);
   begin
      pragma Assert (R * Row_Size (T) + Row_Size (T) <= Cap (Where, T) * Row_Size (T));
      for I in 0 .. Row_Size (T) - 1 loop
         Image (I) := Store (Base + I);
      end loop;
      return Image;
   end Load;

   procedure Save (Store : in out Bytes; Where : Words; T : Stored; R : Big; Image : Row_Image) is
      Base : constant Big := Region_Of (Where, T) + R * Row_Size (T);
   begin
      pragma Assert (R * Row_Size (T) + Row_Size (T) <= Cap (Where, T) * Row_Size (T));
      for I in 0 .. Row_Size (T) - 1 loop
         Store (Base + I) := Image (I);
      end loop;
   end Save;

   procedure Append (Store : in out Bytes; Where : in out Words; T : Stored; Image : Row_Image; Ok : out Boolean) is
   begin
      Ok := Has_Room (Where, T);
      if Ok then
         Save (Store, Where, T, Count (Where, T), Image);
         Where (Slot (T, Filled)) := Where (Slot (T, Filled)) + 1;
      end if;
   end Append;

   procedure Truncate (Room : Big; Where : in out Words; T : Stored; To : Big) is
      Old : constant Words := Where with Ghost;
   begin
      Where (Slot (T, Filled)) := U32 (To);
      pragma Assert (for all U in Stored =>
                       Region_Of (Where, U) = Region_Of (Old, U) and then Cap (Where, U) = Cap (Old, U));
      pragma Assert (for all U in Stored => (if U /= T then Count (Where, U) = Count (Old, U)));
      pragma Assert (Count (Where, T) <= Count (Old, T));
      pragma Assert (for all U in Stored => Placed (Room, Where, U));
   end Truncate;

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

end Lw.Store;
