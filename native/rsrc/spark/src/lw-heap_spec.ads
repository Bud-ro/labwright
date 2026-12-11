with Lw.Rows;        use Lw.Rows;
with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;

package Lw.Heap_Spec with
  Pure,

  Always_Terminates
is

   function Head_Encodes (Lead : U8; Low : U8; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Fits (B'Length, At_Offset, Pair_Len) and then B (At_Offset) = Lead
       and then B (At_Offset + 1) = Low);

   function Oid_Encodes (Value : U32; Wide : Boolean; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then (if Wide then
        Fits (B'Length, At_Offset, Wide_Oid_Len)
        and then B (At_Offset) = Wide_Escape_First
        and then B (At_Offset + 1) = Wide_Escape_Second
        and then Be32 (B, At_Offset + Wide_Escape_Len) = Value
      else
        Fits (B'Length, At_Offset, Narrow_Oid_Len) and then Be16 (B, At_Offset) = U16 (Value mod U16_Modulus)));

   function Value_Encodes (Value : U32; Width : U32; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Fits (B'Length, At_Offset, Big (Width))
      and then
        (case Width is
           when 0 => True,
           when 1 => B (At_Offset) = Byte_Of (Value, 0),
           when 2 => B (At_Offset) = Byte_Of (Value, 8) and then B (At_Offset + 1) = Byte_Of (Value, 0),
           when 3 =>
             B (At_Offset) = Byte_Of (Value, 16) and then B (At_Offset + 1) = Byte_Of (Value, 8)
             and then B (At_Offset + 2) = Byte_Of (Value, 0),
           when 4 =>
             B (At_Offset) = Byte_Of (Value, 24) and then B (At_Offset + 1) = Byte_Of (Value, 16)
             and then B (At_Offset + 2) = Byte_Of (Value, 8) and then B (At_Offset + 3) = Byte_Of (Value, 0),
           when others => False))
   with Pre => At_Offset >= 0;

   function Item_Size (Item : Item_Row) return Big is
     (if Item.Kind = Code (Wide_Oid_Item) then 1 + Wide_Oid_Len else Long_Item_Len);

   function Item_Encodes (Item : Item_Row; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Fits (B'Length, At_Offset, Item_Size (Item))
      and then
        (if Item.Kind = Code (Number_Item) then
           B (At_Offset) = Number_Tag and then Be16 (B, At_Offset + 1) = U16 (Item.Value mod U16_Modulus)
         elsif Item.Kind = Code (Number_Fa_Item) then
           B (At_Offset) = Number_Fa_Tag and then Be16 (B, At_Offset + 1) = U16 (Item.Value mod U16_Modulus)
         elsif Item.Kind = Code (Oid_Item) then
           B (At_Offset) = Oid_Tag and then Oid_Encodes (Item.Value, False, B, At_Offset + 1)
         elsif Item.Kind = Code (Wide_Oid_Item) then
           B (At_Offset) = Oid_Tag and then Oid_Encodes (Item.Value, True, B, At_Offset + 1)
         else False))
   with Pre => At_Offset >= 0;

   Max_Items : constant := Max_List_Items;

   function Items_Size (Items : Item_Array; First : Big; Count : Big) return Big is
     (if Count = 0 then 0 else Items_Size (Items, First, Count - 1) + Item_Size (Items (First + Count - 1)))
   with
     Pre               => Items'First = 0 and then First >= 0 and then Count in 0 .. Max_Items
       and then First + Count <= Items'Length,
     Post              => Items_Size'Result in 0 .. Count * (1 + Wide_Oid_Len),
     Subprogram_Variant => (Decreases => Count);

   function Items_Encode (Items : Item_Array; First : Big; Count : Big; B : Byte_Array; At_Offset : Big) return Boolean is
     (Items'First = 0 and then B'First = 0 and then (if Count = 0 then True
      else
        Items_Encode (Items, First, Count - 1, B, At_Offset)
        and then Item_Encodes (Items (First + Count - 1), B, At_Offset + Items_Size (Items, First, Count - 1))))
   with
     Pre               =>
       First >= 0 and then Count in 0 .. Max_Items and then First + Count <= Items'Length
       and then At_Offset in 0 .. 2 * U32_Last,
     Subprogram_Variant => (Decreases => Count);

   function Object_Lead (Rec : Record_Row) return U8 is (Open_First or Page_Of (Rec.Id));

   function Number_Lead (Rec : Record_Row) return U8 is
     (U8 (Nibble_Of_Width (Rec.Extent, Has (Rec.Form, Flag_Set))) * Nibble_Modulus + Attribute_Low_First
      + Page_Of (Rec.Id));

   function Length_Width_Of (Rec : Record_Row) return Length_Width is
     (Written_Width (Big (Rec.Extent), Has (Rec.Form, Long_Length)));

   function Counted_Head_Len (Rec : Record_Row) return Big is (Counted_Head + Width_Bytes (Length_Width_Of (Rec)));

   function Count_Encodes (Rec : Record_Row; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Fits (B'Length, At_Offset, Counted_Head_Len (Rec))
      and then
        (case Length_Width_Of (Rec) is
           when Byte_Width => B (At_Offset + Counted_Len_At) = U8 (Rec.Extent mod U8_Modulus),
           when Half_Width =>
             B (At_Offset + Counted_Len_At) = Half_Marker
             and then Be16 (B, At_Offset + Counted_Head) = U16 (Rec.Extent mod U16_Modulus),
           when Word_Width =>
             B (At_Offset + Counted_Len_At) = Word_Marker and then Be32 (B, At_Offset + Counted_Head) = Rec.Extent))
   with Pre => At_Offset in 0 .. U32_Last;

   function List_Fits (Rec : Record_Row; Items : Item_Array) return Boolean is
     (Items'First = 0 and then Rec.Extent <= Max_Items and then Big (Rec.Value) + Big (Rec.Extent) <= Items'Length);

   function Held_Size (Rec : Record_Row) return Big is
     (if Oid_Written (Rec.Form) then Oid_Len (Is_Wide (Rec.Value, Rec.Form)) else 0);

   function Held_Encodes (Rec : Record_Row; B : Byte_Array; Tag_At : Big) return Boolean is
     (B'First = 0 and then Fits (B'Length, Tag_At, 1) and then B (Tag_At) = Oid_Tag_Of (Rec.Form)
      and then (if Oid_Written (Rec.Form) then Oid_Encodes (Rec.Value, Is_Wide (Rec.Value, Rec.Form), B, Tag_At + 1)))
   with Pre => Tag_At >= 0;

   function Oid_Record_Size (Rec : Record_Row; At_Oid : Big) return Big is (At_Oid + Held_Size (Rec))
   with Pre => At_Oid in 0 .. Object_Oid_At;

   function List_Size (Rec : Record_Row; Items : Item_Array) return Big is
     (if Has (Rec.Form, Short_List) then List_Items_At + Short_Item_Len * Big (Rec.Extent)
      else List_Tag_At + Items_Size (Items, Big (Rec.Value), Big (Rec.Extent)))
   with Pre => Items'First = 0 and then List_Fits (Rec, Items);

   function Size (Rec : Record_Row; Items : Item_Array) return Big is
     (case Shape_Of (Rec.Shape) is
        when Object => Oid_Record_Size (Rec, Object_Oid_At),
        when List => List_Size (Rec, Items),
        when Number => Pair_Len + Big (Rec.Extent),
        when Counted => Counted_Head_Len (Rec) + Big (Rec.Extent),
        when Reference => Oid_Record_Size (Rec, Reference_Oid_At),
        when Token => Pair_Len)
   with
     Pre  => Items'First = 0 and then Is_Shape (Rec.Shape)
       and then (if Shape_Of (Rec.Shape) = List then List_Fits (Rec, Items)),
     Post => Size'Result in Pair_Len .. 2 * U32_Last;

   function Short_Items_Encode (Rec : Record_Row; Items : Item_Array; B : Byte_Array; At_Offset : Big) return Boolean is
     (Items'First = 0 and then B'First = 0 and then (for all I in 0 .. Big (Rec.Extent) - 1 =>
        Be16 (B, At_Offset + List_Items_At + Short_Item_Len * I)
        = U16 (Items (Big (Rec.Value) + I).Value mod U16_Modulus)))
   with
     Pre => List_Fits (Rec, Items) and then At_Offset >= 0
       and then Fits (B'Length, At_Offset, List_Items_At + Short_Item_Len * Big (Rec.Extent));

   function Payload_Encodes (Rec : Record_Row; Pool : Byte_Array; B : Byte_Array; At_Offset : Big) return Boolean is
     (Pool'First = 0 and then B'First = 0 and then Fits (Pool'Length, Big (Rec.Value), Big (Rec.Extent))
      and then Fits (B'Length, At_Offset + Counted_Head_Len (Rec), Big (Rec.Extent))
      and then Same (B, At_Offset + Counted_Head_Len (Rec), Pool, Big (Rec.Value), Big (Rec.Extent)))
   with Pre => At_Offset in 0 .. U32_Last;

   function Object_Encodes (Rec : Record_Row; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Head_Encodes (Object_Lead (Rec), Id_Byte (Rec.Id), B, At_Offset)
      and then Fits (B'Length, At_Offset, Object_Oid_At)
      and then B (At_Offset + List_Count_At) = Object_Items
      and then B (At_Offset + List_Tag_At) = Number_Tag
      and then Be16 (B, At_Offset + Object_Class_At) = U16 (Rec.Extent mod U16_Modulus)
      and then Held_Encodes (Rec, B, At_Offset + Object_Oid_Tag_At))
   with Pre => At_Offset in 0 .. U32_Last;

   function List_Encodes (Rec : Record_Row; Items : Item_Array; B : Byte_Array; At_Offset : Big) return Boolean is
     (Items'First = 0 and then B'First = 0 and then List_Fits (Rec, Items)
      and then Head_Encodes (Object_Lead (Rec), Id_Byte (Rec.Id), B, At_Offset)
      and then Fits (B'Length, At_Offset, List_Tag_At)
      and then B (At_Offset + List_Count_At) = U8 (Rec.Extent mod U8_Modulus)
      and then
        (if Has (Rec.Form, Short_List) then
           Fits (B'Length, At_Offset, List_Items_At + Short_Item_Len * Big (Rec.Extent))
           and then B (At_Offset + List_Tag_At) = Short_Tag
           and then Short_Items_Encode (Rec, Items, B, At_Offset)
         else Items_Encode (Items, Big (Rec.Value), Big (Rec.Extent), B, At_Offset + List_Tag_At)))
   with Pre => At_Offset in 0 .. U32_Last;

   function Number_Encodes (Rec : Record_Row; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Rec.Extent <= Max_Number_Width
      and then Head_Encodes (Number_Lead (Rec), Id_Byte (Rec.Id), B, At_Offset)
      and then Value_Encodes (Rec.Value, Rec.Extent, B, At_Offset + Pair_Len))
   with Pre => At_Offset in 0 .. U32_Last;

   function Counted_Encodes (Rec : Record_Row; Pool : Byte_Array; B : Byte_Array; At_Offset : Big) return Boolean is
     (Pool'First = 0 and then B'First = 0
       and then Head_Encodes (Counted_Opcode + Page_Of (Rec.Id), Id_Byte (Rec.Id), B, At_Offset)
      and then Count_Encodes (Rec, B, At_Offset)
      and then Payload_Encodes (Rec, Pool, B, At_Offset))
   with Pre => At_Offset in 0 .. U32_Last;

   function Reference_Encodes (Rec : Record_Row; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Head_Encodes (Reference_First or Page_Of (Rec.Id), Id_Byte (Rec.Id), B, At_Offset)
      and then Fits (B'Length, At_Offset, Reference_Oid_At)
      and then B (At_Offset + List_Count_At) = Reference_Items
      and then Held_Encodes (Rec, B, At_Offset + List_Tag_At))
   with Pre => At_Offset in 0 .. U32_Last;

   function Token_Encodes (Rec : Record_Row; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Head_Encodes (U8 (Rec.Value mod U8_Modulus), Id_Byte (Rec.Id), B, At_Offset))
   with Pre => At_Offset in 0 .. U32_Last;

   function Encodes (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B : Byte_Array; At_Offset : Big) return Boolean is
     (Items'First = 0 and then Pool'First = 0 and then B'First = 0 and then Is_Shape (Rec.Shape)
      and then At_Offset in 0 .. U32_Last
      and then
        (case Shape_Of (Rec.Shape) is
           when Object => Object_Encodes (Rec, B, At_Offset),
           when List => List_Encodes (Rec, Items, B, At_Offset),
           when Number => Number_Encodes (Rec, B, At_Offset),
           when Counted => Counted_Encodes (Rec, Pool, B, At_Offset),
           when Reference => Reference_Encodes (Rec, B, At_Offset),
           when Token => Token_Encodes (Rec, B, At_Offset)));

   function Close_Encodes (Open : Record_Row; B : Byte_Array; At_Offset : Big) return Boolean is
     (B'First = 0 and then Head_Encodes (Close_First or Page_Of (Open.Id), Id_Byte (Open.Id), B, At_Offset));

end Lw.Heap_Spec;
