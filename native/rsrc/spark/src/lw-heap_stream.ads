with Lw.Rows;        use Lw.Rows;
with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Spec;   use Lw.Heap_Spec;

package Lw.Heap_Stream with
  Pure,
  Ghost,
  Always_Terminates
is

   Cap : constant := 2 ** 40;

   function Clamp (X : Big) return Big is (if X > Cap then Cap else X) with
     Pre => X >= 0, Post => Clamp'Result in 0 .. Cap;

   function Live (Rec : Record_Row; K : Big) return Boolean is (Opens (Rec.Shape) and then Big (Rec.Scope_End) > K);

   function Closes (Rec : Record_Row) return Boolean is (Opens (Rec.Shape) and then not Has (Rec.Form, Unclosed));

   function Row_Ok (Records : Record_Array; First : Big; J : Big) return Boolean is
     (Records'First = 0 and then First >= 0 and then J in First - 1 .. Records'Length - 1);

   function Inner (Records : Record_Array; First : Big; J : Big; K : Big) return Big is
     (if J < First then First - 1
      elsif Live (Records (J), K) then J
      else Inner (Records, First, Inner (Records, First, J - 1, J), K))
   with
     Pre                => Records'First = 0 and then Row_Ok (Records, First, J),
     Post               => Inner'Result in First - 1 .. J
       and then (if Inner'Result >= First then Live (Records (Inner'Result), K)),
     Subprogram_Variant => (Decreases => J);

   function Up (Records : Record_Array; First : Big; J : Big) return Big is (Inner (Records, First, J - 1, J)) with
     Pre  => Records'First = 0 and then First >= 0 and then J in First .. Records'Length - 1,
     Post => Up'Result in First - 1 .. J - 1;

   function Pops_Len (Records : Record_Array; First : Big; J : Big; K : Big) return Big is
     (if J < First or else Live (Records (J), K) then 0
      else (if Closes (Records (J)) then Pair_Len else 0) + Pops_Len (Records, First, Up (Records, First, J), K))
   with
     Pre                => Records'First = 0 and then Row_Ok (Records, First, J),
     Post               => Pops_Len'Result in 0 .. Pair_Len * (J - First + 1),
     Subprogram_Variant => (Decreases => J);

   function Pops_Encode (Records : Record_Array; First : Big; J : Big; K : Big; B : Byte_Array; At_Offset : Big)
     return Boolean
   is
     (Records'First = 0 and then B'First = 0 and then (if J < First or else Live (Records (J), K) then True
      elsif Closes (Records (J)) then
        Close_Encodes (Records (J), B, At_Offset)
        and then Pops_Encode (Records, First, Up (Records, First, J), K, B, At_Offset + Pair_Len)
      else Pops_Encode (Records, First, Up (Records, First, J), K, B, At_Offset)))
   with
     Pre                => Row_Ok (Records, First, J) and then At_Offset >= 0
       and then At_Offset + Pair_Len * (J - First + 1) <= 3 * Cap,
     Subprogram_Variant => (Decreases => J);

   function Size_Of (Rec : Record_Row; Items : Item_Array) return Big is
     (if Is_Shape (Rec.Shape) and then (if Shape_Of (Rec.Shape) = List then List_Fits (Rec, Items))
      then Size (Rec, Items)
      else 0)
   with Pre => Items'First = 0, Post => Size_Of'Result in 0 .. 2 * U32_Last;

   function Before (Records : Record_Array; First : Big; Items : Item_Array; I : Big) return Big is
     (if I <= First then Length_Word
      else
        Clamp
          (Clamp (Before (Records, First, Items, I - 1) + Pops_Len (Records, First, I - 2, I - 1))
           + Size_Of (Records (I - 1), Items)))
   with
     Pre                => Records'First = 0 and then Items'First = 0 and then First >= 0
       and then I in First .. Records'Length,
     Post               => Before'Result in Length_Word .. Cap,
     Subprogram_Variant => (Decreases => I);

   function Rec_At (Records : Record_Array; First : Big; Items : Item_Array; I : Big) return Big is
     (Clamp (Before (Records, First, Items, I) + Pops_Len (Records, First, I - 1, I)))
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then First >= 0 and then I in First .. Records'Length,
     Post => Rec_At'Result in 0 .. Cap;

   function Upto
     (Records : Record_Array; First : Big; Items : Item_Array; Pool : Byte_Array; I : Big; B : Byte_Array; Base : Big)
     return Boolean
   is
     (Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B'First = 0
       and then (if I <= First then True
      else
        Upto (Records, First, Items, Pool, I - 1, B, Base)
        and then Pops_Encode (Records, First, I - 2, I - 1, B, Base + Before (Records, First, Items, I - 1))
        and then Encodes (Records (I - 1), Items, Pool, B, Base + Rec_At (Records, First, Items, I - 1))))
   with
     Pre                => First >= 0 and then I in First .. Records'Length and then Base in 0 .. Cap,
     Subprogram_Variant => (Decreases => I);

   function Length_Encodes
     (Has_Length : Boolean; Length_Dev : Span; Pool : Byte_Array; B : Byte_Array; Base : Big; Len : Big) return Boolean
   is
     (Pool'First = 0 and then B'First = 0 and then Fits (B'Length, Base, Length_Word)
      and then
        (if Has_Length then
           Big (Length_Dev.Len) = Length_Word
           and then Fits (Pool'Length, Big (Length_Dev.First), Length_Word)
           and then Same (B, Base, Pool, Big (Length_Dev.First), Length_Word)
         else Be32 (B, Base) = U32 ((Len - Length_Word) mod 2 ** 32)))
   with Pre => Base >= 0 and then Len >= Length_Word;

   function Tail_At (Records : Record_Array; First : Big; Items : Item_Array; Last : Big) return Big is
     (Clamp (Before (Records, First, Items, Last) + Pops_Len (Records, First, Last - 1, Last)))
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then First >= 0 and then Last in First .. Records'Length,
     Post => Tail_At'Result in 0 .. Cap;

   function Heap_Encodes
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      B          : Byte_Array;
      Base       : Big;
      Len        : Big)
      return Boolean
   is
     (Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B'First = 0 and then First >= 0
       and then Last in First .. Records'Length and then Len in Length_Word .. U32_Last
      and then Base in 0 .. U32_Last and then Fits (B'Length, Base, Len)
      and then Length_Encodes (Has_Length, Length_Dev, Pool, B, Base, Len)
      and then Upto (Records, First, Items, Pool, Last, B, Base)
      and then Pops_Encode (Records, First, Last - 1, Last, B, Base + Before (Records, First, Items, Last))
      and then Inner (Records, First, Last - 1, Last) = First - 1
      and then Tail_At (Records, First, Items, Last) + Big (Tail.Len) = Len
      and then Fits (Pool'Length, Big (Tail.First), Big (Tail.Len))
      and then Same (B, Base + Tail_At (Records, First, Items, Last), Pool, Big (Tail.First), Big (Tail.Len)));

   function Top (Records : Record_Array; First : Big; J : Big) return Big is
     (if J < First then First - 1 elsif Opens (Records (J).Shape) then J else Up (Records, First, J))
   with
     Pre  => Records'First = 0 and then Row_Ok (Records, First, J),
     Post => Top'Result in First - 1 .. J;

   function Top_Of (Scopes : U32_Array; Depth : Big; First : Big) return Big is
     (if Depth = 0 then First - 1 else Big (Scopes (Depth - 1)))
   with Pre => Scopes'First = 0 and then First >= 0 and then Depth in 0 .. Scopes'Length;

   function Stack_Ok (Records : Record_Array; First : Big; Scopes : U32_Array; Depth : Big) return Boolean is
     (Records'First = 0 and then Scopes'First = 0 and then First >= 0 and then Depth in 0 .. Scopes'Length
      and then (for all D in 0 .. Depth - 1 =>
                  Big (Scopes (D)) in First .. Records'Length - 1
                  and then Opens (Records (Big (Scopes (D))).Shape)
                  and then Up (Records, First, Big (Scopes (D))) = (if D = 0 then First - 1 else Big (Scopes (D - 1)))));

end Lw.Heap_Stream;
