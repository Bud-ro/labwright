with Lw.Heap_Stream_Lemmas; use Lw.Heap_Stream_Lemmas;

package body Lw.Heap_Shift is

   procedure Part (B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big; Len : Big; Offset : Big; N : Big) is
      pragma Unreferenced (Len);
   begin
      pragma Assert (for all X in 0 .. N - 1 => B1 (A1 + (Offset + X)) = B2 (A2 + (Offset + X)));
   end Part;

   procedure Length_Shift
     (Has_Length : Boolean; Length_Dev : Span; Pool : Byte_Array; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big; Len : Big)
   is
      pragma Unreferenced (Length_Dev, Pool, Len);
   begin
      pragma Assert (for all X in Big range 0 .. Length_Word - 1 => B1 (A1 + X) = B2 (A2 + X));
      pragma Assert (B1 (A1) = B2 (A2) and then B1 (A1 + 1) = B2 (A2 + 1) and then B1 (A1 + 2) = B2 (A2 + 2)
                     and then B1 (A1 + 3) = B2 (A2 + 3));
      if not Has_Length then
         pragma Assert (Be32 (B2, A2) = Be32 (B1, A1));
      end if;
   end Length_Shift;

   procedure Items_Shift
     (Items : Item_Array; First : Big; Count : Big; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   is
      Head : Big;
   begin
      if Count = 0 then
         return;
      end if;
      Head := Items_Size (Items, First, Count - 1);
      pragma Assert (Same (B1, A1, B2, A2, Head));
      Items_Shift (Items, First, Count - 1, B1, A1, B2, A2);
      pragma Assert
        (for all X in 0 .. Item_Size (Items (First + Count - 1)) - 1 => B1 (A1 + Head + X) = B2 (A2 + Head + X));
      pragma Assert (Item_Encodes (Items (First + Count - 1), B2, A2 + Head));
   end Items_Shift;

   procedure Encodes_Shift
     (Rec : Record_Row; Items : Item_Array; Pool : Byte_Array; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   is
      N : Big;
   begin
      Encodes_Fits (Rec, Items, Pool, B1, A1);
      N := Size (Rec, Items);
      pragma Assert (Size_Of (Rec, Items) = N);
      pragma Assert (for all X in 0 .. N - 1 => B1 (A1 + X) = B2 (A2 + X));
      pragma Assert (B1 (A1 + 0) = B2 (A2 + 0) and then B1 (A1 + 1) = B2 (A2 + 1));
      case Shape_Of (Rec.Shape) is
         when Object =>
            pragma Assert (Object_Encodes (Rec, B2, A2));
         when List =>
            if Has (Rec.Form, Short_List) then
               pragma Assert (for all I in 0 .. Big (Rec.Extent) - 1 => List_Items_At + Short_Item_Len * I + 1 < N);
               pragma Assert
                 (for all I in 0 .. Big (Rec.Extent) - 1 =>
                    B2 (A2 + (List_Items_At + Short_Item_Len * I)) = B1 (A1 + (List_Items_At + Short_Item_Len * I))
                    and then B2 (A2 + (List_Items_At + Short_Item_Len * I + 1))
                             = B1 (A1 + (List_Items_At + Short_Item_Len * I + 1)));
               pragma Assert
                 (for all I in 0 .. Big (Rec.Extent) - 1 =>
                    Be16 (B2, A2 + List_Items_At + Short_Item_Len * I)
                    = Be16 (B1, A1 + List_Items_At + Short_Item_Len * I));
               pragma Assert (Short_Items_Encode (Rec, Items, B2, A2));
            else
               Part (B1, A1, B2, A2, N, List_Tag_At, N - List_Tag_At);
               Items_Shift (Items, Big (Rec.Value), Big (Rec.Extent), B1, A1 + List_Tag_At, B2, A2 + List_Tag_At);
            end if;
            pragma Assert (List_Encodes (Rec, Items, B2, A2));
         when Number =>
            pragma Assert (Number_Encodes (Rec, B2, A2));
         when Counted =>
            Part (B1, A1, B2, A2, N, Counted_Head_Len (Rec), Big (Rec.Extent));
            pragma Assert
              (for all X in 0 .. Big (Rec.Extent) - 1 =>
                 B2 (A2 + Counted_Head_Len (Rec) + X) = Pool (Big (Rec.Value) + X));
            pragma Assert (Payload_Encodes (Rec, Pool, B2, A2));
            pragma Assert (Counted_Encodes (Rec, Pool, B2, A2));
         when Reference =>
            pragma Assert (Reference_Encodes (Rec, B2, A2));
         when Token =>
            pragma Assert (Token_Encodes (Rec, B2, A2));
      end case;
   end Encodes_Shift;

   procedure Pops_Shift
     (Records : Record_Array; First : Big; J : Big; K : Big; B1 : Byte_Array; A1 : Big; B2 : Byte_Array; A2 : Big)
   is
   begin
      if J < First or else Live (Records (J), K) then
         return;
      end if;
      if Closes (Records (J)) then
         pragma Assert (B2 (A2) = B1 (A1) and then B2 (A2 + 1) = B1 (A1 + 1));
         pragma Assert (Pops_Len (Records, First, J, K) = Pair_Len + Pops_Len (Records, First, Up (Records, First, J), K));
         pragma Assert
           (Same (B1, A1 + Pair_Len, B2, A2 + Pair_Len, Pops_Len (Records, First, Up (Records, First, J), K)));
         Pops_Shift (Records, First, Up (Records, First, J), K, B1, A1 + Pair_Len, B2, A2 + Pair_Len);
      else
         Pops_Shift (Records, First, Up (Records, First, J), K, B1, A1, B2, A2);
      end if;
   end Pops_Shift;

   procedure Upto_Shift
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B1 : Byte_Array; Base1 : Big;
      B2      : Byte_Array; Base2 : Big)
   is
      Prior  : Big;
      Pops   : Big;
      At_Rec : Big;
   begin
      if I <= First then
         return;
      end if;
      Prior := Before (Records, First, Items, I - 1);
      Pops := Pops_Len (Records, First, I - 2, I - 1);
      At_Rec := Rec_At (Records, First, Items, I - 1);
      pragma Assert (At_Rec = Prior + Pops);
      pragma Assert (Before (Records, First, Items, I) = At_Rec + Size_Of (Records (I - 1), Items));
      Part (B1, Base1, B2, Base2, Before (Records, First, Items, I), 0, Prior);
      Upto_Shift (Records, First, Items, Pool, I - 1, B1, Base1, B2, Base2);
      Part (B1, Base1, B2, Base2, Before (Records, First, Items, I), Prior, Pops);
      Pops_Shift (Records, First, I - 2, I - 1, B1, Base1 + Prior, B2, Base2 + Prior);
      Part (B1, Base1, B2, Base2, Before (Records, First, Items, I), At_Rec, Size_Of (Records (I - 1), Items));
      Encodes_Shift (Records (I - 1), Items, Pool, B1, Base1 + At_Rec, B2, Base2 + At_Rec);
   end Upto_Shift;

   procedure Heap_Shift
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      B1         : Byte_Array;
      Base1      : Big;
      B2         : Byte_Array;
      Base2      : Big;
      Len        : Big)
   is
      Body_End : constant Big := Before (Records, First, Items, Last);
      Tail_At1 : constant Big := Tail_At (Records, First, Items, Last);
      Pops     : constant Big := Pops_Len (Records, First, Last - 1, Last);
   begin
      pragma Assert (Tail_At1 = Body_End + Pops);
      pragma Assert (Tail_At1 <= Len);
      Part (B1, Base1, B2, Base2, Len, 0, Length_Word);
      Length_Shift (Has_Length, Length_Dev, Pool, B1, Base1, B2, Base2, Len);
      Part (B1, Base1, B2, Base2, Len, 0, Body_End);
      Upto_Shift (Records, First, Items, Pool, Last, B1, Base1, B2, Base2);
      Part (B1, Base1, B2, Base2, Len, Body_End, Pops);
      Pops_Shift (Records, First, Last - 1, Last, B1, Base1 + Body_End, B2, Base2 + Body_End);
      Part (B1, Base1, B2, Base2, Len, Tail_At1, Big (Tail.Len));
      pragma Assert
        (for all X in 0 .. Big (Tail.Len) - 1 => B2 (Base2 + Tail_At1 + X) = Pool (Big (Tail.First) + X));
   end Heap_Shift;

end Lw.Heap_Shift;
