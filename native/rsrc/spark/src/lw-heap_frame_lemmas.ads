with Lw.Rows;        use Lw.Rows;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Spec;   use Lw.Heap_Spec;
with Lw.Heap_Stream; use Lw.Heap_Stream;

package Lw.Heap_Frame_Lemmas with
  Pure,
  Ghost,
  Always_Terminates
is

   function Same_Fields (R1 : Record_Row; R2 : Record_Row) return Boolean is
     (R1.Id = R2.Id and then R1.Shape = R2.Shape and then R1.Value = R2.Value and then R1.Extent = R2.Extent);

   function Unclosed_Only (F1 : U8; F2 : U8) return Boolean is
     (for all B in Form_Bit => B = Unclosed or else Has (F1, B) = Has (F2, B));

   function Row_Similar (R1 : Record_Row; R2 : Record_Row; Kmax : Big) return Boolean is
     (Same_Fields (R1, R2)
      and then ((R1.Scope_End = R2.Scope_End and then R1.Form = R2.Form)
                or else (Opens (R1.Shape) and then Big (R1.Scope_End) > Kmax and then Big (R2.Scope_End) > Kmax
                         and then Unclosed_Only (R1.Form, R2.Form))));

   function Similar (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big) return Boolean is
     (R1'First = 0 and then R2'First = 0 and then R1'Length = R2'Length and then First >= 0
       and then Hi in First - 1 .. R1'Length - 1 and then Hi <= Kmax
      and then (for all X in First .. Hi => Row_Similar (R1 (X), R2 (X), Kmax)));

   procedure Record_Similar (R1 : Record_Row; R2 : Record_Row; Items : Item_Array; Pool : Byte_Array; B : Byte_Array; At_Offset : Big)
   with
     Pre  => Items'First = 0 and then Pool'First = 0 and then B'First = 0 and then Same_Fields (R1, R2)
       and then Unclosed_Only (R1.Form, R2.Form),
     Post => Size_Of (R1, Items) = Size_Of (R2, Items)
       and then Encodes (R1, Items, Pool, B, At_Offset) = Encodes (R2, Items, Pool, B, At_Offset);

   procedure Inner_Similar (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big; J : Big; K : Big)
   with
     Pre  => R1'First = 0 and then R2'First = 0 and then Similar (R1, R2, First, Hi, Kmax)
       and then J in First - 1 .. Hi and then K <= Kmax,
     Post => Inner (R1, First, J, K) = Inner (R2, First, J, K),
     Subprogram_Variant => (Decreases => J);

   procedure Pops_Similar
     (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big; J : Big; K : Big; B : Byte_Array;
      At_Offset : Big)
   with
     Pre  => R1'First = 0 and then R2'First = 0 and then B'First = 0 and then Similar (R1, R2, First, Hi, Kmax)
       and then J in First - 1 .. Hi and then K <= Kmax
       and then At_Offset >= 0 and then At_Offset + Pair_Len * (J - First + 1) <= 3 * Cap,
     Post => Pops_Len (R1, First, J, K) = Pops_Len (R2, First, J, K)
       and then Pops_Encode (R1, First, J, K, B, At_Offset) = Pops_Encode (R2, First, J, K, B, At_Offset),
     Subprogram_Variant => (Decreases => J);

   procedure Upto_Similar
     (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big; Items : Item_Array; Pool : Byte_Array;
      I : Big; B : Byte_Array; Base : Big)
   with
     Pre  => R1'First = 0 and then R2'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B'First = 0
       and then Similar (R1, R2, First, Hi, Kmax) and then I in First .. Hi + 1 and then Base in 0 .. Cap,
     Post => Before (R1, First, Items, I) = Before (R2, First, Items, I)
       and then Upto (R1, First, Items, Pool, I, B, Base) = Upto (R2, First, Items, Pool, I, B, Base),
     Subprogram_Variant => (Decreases => I);

   function Refs (Records : Record_Array; First : Big; I : Big; Item_Count : Big; Pool_Len : Big) return Boolean is
     (Records'First = 0 and then (for all X in First .. I - 1 =>
        (if Records (X).Shape = Code (List) then Big (Records (X).Value) + Big (Records (X).Extent) <= Item_Count)
        and then (if Records (X).Shape = Code (Counted) then
                    Big (Records (X).Value) + Big (Records (X).Extent) <= Pool_Len)))
   with Pre => First >= 0 and then I in First .. Records'Length;

   function Tables_Agree
     (Items1 : Item_Array; Items2 : Item_Array; Pool1 : Byte_Array; Pool2 : Byte_Array; Item_Count : Big; Pool_Len : Big)
     return Boolean
   is
     (Items1'First = 0 and then Items2'First = 0 and then Pool1'First = 0 and then Pool2'First = 0
       and then Items1'Length = Items2'Length and then Item_Count in 0 .. Items1'Length
      and then Pool_Len in 0 .. Pool1'Length and then Pool_Len <= Pool2'Length
      and then (for all X in 0 .. Item_Count - 1 => Items1 (X) = Items2 (X))
      and then (for all X in 0 .. Pool_Len - 1 => Pool1 (X) = Pool2 (X)));

   procedure Record_Tables
     (Rec : Record_Row; Items1 : Item_Array; Items2 : Item_Array; Pool1 : Byte_Array; Pool2 : Byte_Array; Item_Count : Big;
      Pool_Len : Big; B : Byte_Array; At_Offset : Big)
   with
     Pre  => Items1'First = 0 and then Items2'First = 0 and then Pool1'First = 0 and then Pool2'First = 0
       and then B'First = 0 and then Tables_Agree (Items1, Items2, Pool1, Pool2, Item_Count, Pool_Len)
       and then (if Rec.Shape = Code (List) then Big (Rec.Value) + Big (Rec.Extent) <= Item_Count)
       and then (if Rec.Shape = Code (Counted) then Big (Rec.Value) + Big (Rec.Extent) <= Pool_Len),
     Post => Size_Of (Rec, Items1) = Size_Of (Rec, Items2)
       and then Encodes (Rec, Items1, Pool1, B, At_Offset) = Encodes (Rec, Items2, Pool2, B, At_Offset);

   procedure Upto_Tables
     (Records : Record_Array; First : Big; Items1 : Item_Array; Items2 : Item_Array; Pool1 : Byte_Array; Pool2 : Byte_Array;
      Item_Count : Big; Pool_Len : Big; I : Big; B : Byte_Array; Base : Big)
   with
     Pre  => Records'First = 0 and then Items1'First = 0 and then Items2'First = 0 and then Pool1'First = 0
       and then Pool2'First = 0 and then B'First = 0 and then First >= 0 and then I in First .. Records'Length
       and then Base in 0 .. Cap
       and then Tables_Agree (Items1, Items2, Pool1, Pool2, Item_Count, Pool_Len)
       and then Refs (Records, First, I, Item_Count, Pool_Len),
     Post => Before (Records, First, Items1, I) = Before (Records, First, Items2, I)
       and then Upto (Records, First, Items1, Pool1, I, B, Base) = Upto (Records, First, Items2, Pool2, I, B, Base),
     Subprogram_Variant => (Decreases => I);

   function Changed_At (R1 : Record_Array; R2 : Record_Array; T : Big) return Boolean is
     (R1'First = 0 and then R2'First = 0 and then R1'Length = R2'Length and then T in R1'Range
      and then (for all X in R1'Range => (if X /= T then R1 (X) = R2 (X))));

   procedure Pop_Step
     (R1 : Record_Array; R2 : Record_Array; First : Big; T : Big; I : Big; J : Big; B : Byte_Array; At_Offset : Big)
   with
     Pre  => R1'First = 0 and then R2'First = 0 and then B'First = 0 and then First >= 0
       and then Changed_At (R1, R2, T) and then I <= R1'Length and then T in First .. J
       and then J <= I - 1
       and then Same_Fields (R1 (T), R2 (T)) and then Unclosed_Only (R1 (T).Form, R2 (T).Form)
       and then Big (R2 (T).Scope_End) = I and then Live (R1 (T), I) and then Closes (R1 (T))
       and then Inner (R1, First, J, I) = T
       and then (Up (R1, First, T) < First or else Live (R1 (Up (R1, First, T)), I))
       and then At_Offset >= 0 and then At_Offset + Pair_Len * (J - First + 1) <= 3 * Cap,
     Post => Inner (R2, First, J, I) = Up (R1, First, T)
       and then Pops_Len (R2, First, J, I)
                = Pops_Len (R1, First, J, I) + (if Closes (R2 (T)) then Pair_Len else 0)
       and then Pops_Encode (R2, First, J, I, B, At_Offset)
                = (Pops_Encode (R1, First, J, I, B, At_Offset)
                   and then (if Closes (R2 (T)) then
                               Close_Encodes (R1 (T), B, At_Offset + Pops_Len (R1, First, J, I)))),
     Subprogram_Variant => (Decreases => J);

   procedure Without_Unclosed (F : U8) with
     Post => Unclosed_Only (F, F and not Bit (Unclosed)) and then not Has (F and not Bit (Unclosed), Unclosed);

   procedure With_Unclosed (F : U8) with
     Pre  => not Has (F, Unclosed),
     Post => Unclosed_Only (F, With_Bit (F, Unclosed, True)) and then Has (With_Bit (F, Unclosed, True), Unclosed);

   procedure Stack_Similar
     (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big; Scopes : U32_Array; Depth : Big)
   with
     Pre  => R1'First = 0 and then R2'First = 0 and then Scopes'First = 0 and then Similar (R1, R2, First, Hi, Kmax)
       and then Stack_Ok (R1, First, Scopes, Depth)
       and then (for all D in 0 .. Depth - 1 => Big (Scopes (D)) <= Hi),
     Post => Stack_Ok (R2, First, Scopes, Depth);

end Lw.Heap_Frame_Lemmas;
