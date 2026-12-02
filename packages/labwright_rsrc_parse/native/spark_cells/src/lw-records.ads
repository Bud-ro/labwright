package Lw.Records with
  Pure,
  Always_Terminates
is

   Marker_Lead : constant := 16#02#;
   Type_Descriptor_Lead : constant := 16#04#;
   Close_First : constant := 16#08#;
   Close_Pair_Last : constant := 16#09#;
   Close_Last : constant := 16#0b#;
   Open_First : constant := 16#10#;
   Open_Last : constant := 16#13#;
   Ref_Lead : constant := 16#14#;
   Pair_Last_Lead : constant := 16#1f#;
   Counted_Lead : constant := 16#c4#;
   Counted_Plain_Lead : constant := 16#c5#;
   Counted_Wide_Lead : constant := 16#c6#;

   Short_Tag : constant := 16#fb#;
   Oid_Tag : constant := 16#fd#;
   Long_Tag : constant := 16#fe#;

   Marker_Id : constant := 16#fe#;
   Marker_Width : constant := 5;
   Pair_Length : constant := 2;
   Count_At : constant := Pair_Length;
   List_Tag_At : constant := Count_At + 1;
   List_Head : constant := List_Tag_At + 1;
   Counted_Head : constant := Pair_Length + 1;
   Escaped_Head : constant := Counted_Head + 2;
   Escaped_Length : constant := 16#ff#;
   Max_Escaped : constant := 16#ffff#;
   Max_Class : constant := 16#ffff#;
   Max_Count : constant := 16#ff#;
   Wide_Bit : constant := 16#80#;
   Wide_Escape : constant := 16#80#;
   Narrow_Limit : constant := 16#8000#;
   Narrow_Oid : constant := 2;
   Wide_Oid : constant := 6;
   Wide_Value_At : constant := Wide_Oid - 4;
   Class_Size : constant := 2;
   Open_Oid_At : constant := List_Head + Class_Size + 1;
   Ref_Items : constant := 1;
   Open_Items : constant := 2;
   Rect_Length : constant := 8;
   Rect_Half : constant := Rect_Length / 2;
   Element_Size : constant := 2;
   Long_Element : constant := Element_Size + 1;
   Length_Word : constant := 4;
   Stored_Length_Flag : constant := 1;

   Nibble : constant := 16;
   Attribute_Low_First : constant := 4;
   Attribute_Low_Last : constant := 6;

   No_Width : constant := -1;

   subtype Width is Optional_Offset range No_Width .. Marker_Width;

   type Shape is (Unframed, Fixed_Pair, Attribute, Plain_Counted, Escaped_Counted, Reference, Marker, Pair_Or_List);

   function Attribute_Width (Lead : U8) return Width is
     (if Lead mod Nibble not in Attribute_Low_First .. Attribute_Low_Last then No_Width
      else
        (case Lead / Nibble is
           when 16#2# => 1,
           when 16#4# => 2,
           when 16#6# => 3,
           when 16#8# => 4,
           when 16#e# => 0,
           when others => No_Width));

   function Shape_Of (Lead : U8) return Shape is
     (case Lead is
        when Counted_Lead | Counted_Wide_Lead => Escaped_Counted,
        when Counted_Plain_Lead => Plain_Counted,
        when Ref_Lead => Reference,
        when Marker_Lead => Marker,
        when Type_Descriptor_Lead | Close_First | Close_Pair_Last => Fixed_Pair,
        when others =>
          (if Lead <= Pair_Last_Lead then Pair_Or_List
           elsif Attribute_Width (Lead) /= No_Width then Attribute
           else Unframed));

   function Width_Of (Lead : U8) return Width is
     (case Shape_Of (Lead) is
        when Attribute => Attribute_Width (Lead),
        when Marker => Marker_Width,
        when Fixed_Pair | Pair_Or_List => 0,
        when Unframed | Plain_Counted | Escaped_Counted | Reference => No_Width);

   function Escapes (Lead : U8) return Boolean is (Lead = Counted_Lead or else Lead = Counted_Wide_Lead);

   function Is_Open (Lead : U8) return Boolean is (Lead in Open_First .. Open_Last);

   function Is_Close (Lead : U8) return Boolean is (Lead in Close_First .. Close_Last);

   function Stored_Length (Lead : U8) return Boolean is ((Lead and Stored_Length_Flag) /= 0);

   Id_Bits : constant := 8;

   type Tag_Flag is (Alternate, Short, Oid_Items);

   type Element_Width is (One, Two, Four, Eight);

   Width_Shift : constant := Id_Bits + Tag_Flag'Pos (Tag_Flag'Last) + 1;
   Order_Shift : constant := Width_Shift + 2;

   function Flag_Bit (F : Tag_Flag) return U16 is (2 ** (Id_Bits + Tag_Flag'Pos (F)));

   function Id_Of (Tag : U16) return U8 is (U8 (Tag mod 2 ** Id_Bits));

   function Has (Tag : U16; F : Tag_Flag) return Boolean is ((Tag and Flag_Bit (F)) /= 0);

   function Width_Field (Tag : U16) return Element_Width is
     (Element_Width'Val ((Tag / 2 ** Width_Shift) mod (Element_Width'Pos (Element_Width'Last) + 1)));

   function Little_Order (Tag : U16) return Boolean is ((Tag / 2 ** Order_Shift) mod 2 = 1);

   function Make_Tag (Id : U8; Flags : U16; W : Element_Width) return U16 is
     (U16 (Id) or Flags or U16 (Element_Width'Pos (W)) * 2 ** Width_Shift);

end Lw.Records;
