package body Lw.Heap_Frame_State is

   function Framed
     (Records    : Record_Array;
      First      : Big;
      Count      : Big;
      Items      : Item_Array;
      Item_Count : Big;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
      return Boolean
   is
     (Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Scopes'First = 0
       and then Content'First = 0 and then First >= 0 and then Count in First .. Records'Length
       and then Count <= Max_Rows
      and then Item_Count in 0 .. Items'Length and then Pool_Len in 0 .. Pool'Length
      and then Depth in 0 .. Scopes'Length and then Content'Length <= U32_Last and then P in 0 .. Content'Length
      and then P = Before (Records, First, Items, Count) + Pops_Len (Records, First, Count - 1, Count)
      and then Upto (Records, First, Items, Pool, Count, Content, 0)
      and then Pops_Encode (Records, First, Count - 1, Count, Content, Before (Records, First, Items, Count))
      and then Stack_Ok (Records, First, Scopes, Depth)
      and then Open_Scopes (Records, Count, Scopes, Depth)
      and then Ordered (Scopes, Depth)
      and then Top_Of (Scopes, Depth, First) = Inner (Records, First, Count - 1, Count)
      and then Refs (Records, First, Count, Item_Count, Pool_Len));

   procedure Framed_Bounds
     (Records    : Record_Array;
      First      : Big;
      Count      : Big;
      Items      : Item_Array;
      Item_Count : Big;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
   is
   begin
      null;
   end Framed_Bounds;

   procedure Framed_Start
     (Records    : Record_Array;
      First      : Big;
      Items      : Item_Array;
      Item_Count : Big;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      Scopes     : U32_Array;
      Content    : Byte_Array)
   is
      pragma Unreferenced (Item_Count, Pool, Pool_Len, Scopes, Content);
   begin
      pragma Assert (Before (Records, First, Items, First) = Length_Word);
      pragma Assert (Pops_Len (Records, First, First - 1, First) = 0);
      pragma Assert (Inner (Records, First, First - 1, First) = First - 1);
   end Framed_Start;

   procedure Framed_Finish
     (Records    : Record_Array;
      First      : Big;
      Count      : Big;
      I0         : Item_Array;
      Items      : Item_Array;
      Item_Count : Big;
      P0         : Byte_Array;
      Pool       : Byte_Array;
      PL0        : Big;
      Scopes     : U32_Array;
      Content    : Byte_Array;
      P          : Big;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span)
   is
      pragma Unreferenced (Scopes, Has_Length, Length_Dev, Tail);
   begin
      Upto_Tables (Records, First, I0, Items, P0, Pool, Item_Count, PL0, Count, Content, 0);
      pragma Assert (Inner (Records, First, Count - 1, Count) = First - 1);
      pragma Assert (Tail_At (Records, First, Items, Count) = P);
      pragma Assert (Upto (Records, First, Items, Pool, Count, Content, 0));
      pragma Assert
        (Pops_Encode (Records, First, Count - 1, Count, Content, Before (Records, First, Items, Count)));
   end Framed_Finish;

   procedure Ordered_Same (S1 : U32_Array; S2 : U32_Array; Depth : Big) with
     Pre  => S1'First = 0 and then S2'First = 0 and then Ordered (S1, Depth) and then Depth <= S2'Length
       and then (for all D in 0 .. Depth - 1 => S2 (D) = S1 (D)),
     Post => Ordered (S2, Depth)
   is
   begin
      pragma Assert
        (for all D1 in 0 .. Depth - 1 => (for all D2 in D1 + 1 .. Depth - 1 => S1 (D1) < S1 (D2)));
      pragma Assert
        (for all D1 in 0 .. Depth - 1 => (for all D2 in D1 + 1 .. Depth - 1 => S2 (D1) < S1 (D2)));
   end Ordered_Same;

   procedure After_Close
     (R0         : Record_Array;
      Records    : Record_Array;
      First      : Big;
      Count      : Big;
      I0         : Item_Array;
      Items      : Item_Array;
      Item_Count : Big;
      P0         : Byte_Array;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      S0         : U32_Array;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
   is
      T     : constant Big := Big (Scopes (Depth));
      Prior : Big;
   begin
      pragma Assert (Tables_Agree (I0, Items, P0, Pool, Item_Count, Pool_Len));
      Upto_Tables (R0, First, I0, Items, P0, Pool, Item_Count, Pool_Len, Count, Content, 0);
      pragma Assert (Refs (R0, First, Count, Item_Count, Pool_Len));
      pragma Assert (for all D in 0 .. Depth => Scopes (D) = S0 (D));
      pragma Assert (Stack_Ok (R0, First, Scopes, Depth + 1));
      pragma Assert (Open_Scopes (R0, Count, Scopes, Depth + 1));
      Ordered_Same (S0, Scopes, Depth + 1);
      pragma Assert (Framed (R0, First, Count, Items, Item_Count, Pool, Pool_Len, Scopes, Depth + 1, Content, P));
      Prior := Before (R0, First, Items, Count);
      pragma Assert (T < Count and then T >= First);
      pragma Assert (Unclosed_Only (R0 (T).Form, Records (T).Form));
      pragma Assert (Row_Similar (R0 (T), Records (T), Count - 1));
      pragma Assert (for all X in First .. Count - 1 => (if X /= T then Records (X) = R0 (X)));
      pragma Assert (Similar (R0, Records, First, Count - 1, Count - 1));
      Upto_Similar (R0, Records, First, Count - 1, Count - 1, Items, Pool, Count, Content, 0);
      pragma Assert (Top_Of (Scopes, Depth + 1, First) = T);
      pragma Assert (Inner (R0, First, Count - 1, Count) = T);
      pragma Assert (Live (R0 (T), Count));
      pragma Assert (Closes (R0 (T)));
      pragma Assert (Up (R0, First, T) = Top_Of (Scopes, Depth, First));
      pragma Assert (if Depth > 0 then Big (Scopes (Depth - 1)) < T);
      pragma Assert (Up (R0, First, T) < First or else Live (R0 (Up (R0, First, T)), Count));
      Pop_Step (R0, Records, First, T, Count, Count - 1, Content, Prior);
      Stack_Similar (R0, Records, First, Count - 1, Count - 1, Scopes, Depth);
      pragma Assert (for all D in 0 .. Depth - 1 => Big (Scopes (D)) /= T);
      pragma Assert (Open_Scopes (Records, Count, Scopes, Depth));
      pragma Assert (Refs (Records, First, Count, Item_Count, Pool_Len));
      pragma Assert (Top_Of (Scopes, Depth, First) = Inner (Records, First, Count - 1, Count));
   end After_Close;

   procedure Ordered_Push (Scopes : U32_Array; Depth : Big) with
     Pre  => Scopes'First = 0 and then Ordered (Scopes, Depth) and then Depth < Scopes'Length
       and then (for all D in 0 .. Depth - 1 => Scopes (D) < Scopes (Depth)),
     Post => Ordered (Scopes, Depth + 1)
   is
   begin
      pragma Assert
        (for all D1 in 0 .. Depth => (for all D2 in D1 + 1 .. Depth =>
           (if D2 = Depth then Scopes (D1) < Scopes (D2) else Scopes (D1) < Scopes (D2))));
   end Ordered_Push;

   procedure After_Append
     (R0         : Record_Array;
      Records    : Record_Array;
      First      : Big;
      Count      : Big;
      I0         : Item_Array;
      Items      : Item_Array;
      IC0        : Big;
      Item_Count : Big;
      P0         : Byte_Array;
      Pool       : Byte_Array;
      PL0        : Big;
      Pool_Len   : Big;
      S0         : U32_Array;
      Scopes     : U32_Array;
      D0         : Big;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big;
      Advance    : Big)
   is
      Rec   : constant Record_Row := Records (Count);
      Prior : Big;
   begin
      Upto_Tables (R0, First, I0, Items, P0, Pool, IC0, PL0, Count, Content, 0);
      pragma Assert (for all X in First .. Count - 1 => Records (X) = R0 (X));
      pragma Assert (Similar (R0, Records, First, Count - 1, Cap));
      Upto_Similar (R0, Records, First, Count - 1, Cap, Items, Pool, Count, Content, 0);
      Prior := Before (Records, First, Items, Count);
      Pops_Similar (R0, Records, First, Count - 1, Cap, Count - 1, Count, Content, Prior);
      Inner_Similar (R0, Records, First, Count - 1, Cap, Count - 1, Count);
      Stack_Similar (R0, Records, First, Count - 1, Cap, S0, D0);
      pragma Assert (P = Rec_At (Records, First, Items, Count));
      pragma Assert (Size_Of (Rec, Items) = Size (Rec, Items));
      pragma Assert (Upto (Records, First, Items, Pool, Count + 1, Content, 0));
      pragma Assert (Before (Records, First, Items, Count + 1) = P + Advance);
      pragma Assert (Up (Records, First, Count) = Top_Of (S0, D0, First));
      pragma Assert (Top_Of (S0, D0, First) < First or else Live (Records (Top_Of (S0, D0, First)), Count + 1));
      pragma Assert (Pops_Len (Records, First, Count, Count + 1) = 0);
      pragma Assert (Pops_Encode (Records, First, Count, Count + 1, Content, P + Advance));
      if Opens (Rec.Shape) then
         pragma Assert (Inner (Records, First, Count, Count + 1) = Count);
         pragma Assert (Top_Of (Scopes, Depth, First) = Count);
         pragma Assert (for all D in 0 .. D0 - 1 => Scopes (D) = S0 (D));
         pragma Assert (Stack_Ok (Records, First, Scopes, Depth));
         pragma Assert (for all D in 0 .. D0 - 1 => Big (S0 (D)) < Count);
         pragma Assert (for all D in 0 .. D0 - 1 => Scopes (D) < Scopes (D0));
         pragma Assert (Ordered (S0, D0));
         pragma Assert (for all D1 in 0 .. D0 - 1 => (for all D2 in D1 + 1 .. D0 - 1 => S0 (D1) < S0 (D2)));
         pragma Assert (for all D1 in 0 .. D0 - 1 => (for all D2 in D1 + 1 .. D0 - 1 => Scopes (D1) < Scopes (D2)));
         pragma Assert (Ordered (Scopes, D0));
         Ordered_Push (Scopes, D0);
         pragma Assert (Ordered (Scopes, Depth));
      else
         pragma Assert (Top_Of (Scopes, Depth, First) = Top_Of (S0, D0, First));
         Ordered_Same (S0, Scopes, D0);
         pragma Assert (Inner (Records, First, Count, Count + 1) = Top_Of (S0, D0, First));
         pragma Assert (Stack_Ok (Records, First, Scopes, Depth));
      end if;
      pragma Assert (Open_Scopes (Records, Count + 1, Scopes, Depth));
      pragma Assert (Refs (Records, First, Count + 1, Item_Count, Pool_Len));
   end After_Append;

   procedure After_Stop
     (R0         : Record_Array;
      Records    : Record_Array;
      First      : Big;
      Count      : Big;
      I0         : Item_Array;
      Items      : Item_Array;
      IC0        : Big;
      Item_Count : Big;
      P0         : Byte_Array;
      Pool       : Byte_Array;
      PL0        : Big;
      Pool_Len   : Big;
      S0         : U32_Array;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
   is
      pragma Unreferenced (P);
   begin
      Upto_Tables (R0, First, I0, Items, P0, Pool, IC0, PL0, Count, Content, 0);
      pragma Assert (Refs (R0, First, Count, Item_Count, Pool_Len));
      pragma Assert (for all X in First .. Count - 1 => Records (X) = R0 (X));
      pragma Assert (Similar (R0, Records, First, Count - 1, Cap));
      Upto_Similar (R0, Records, First, Count - 1, Cap, Items, Pool, Count, Content, 0);
      Pops_Similar
        (R0, Records, First, Count - 1, Cap, Count - 1, Count, Content, Before (R0, First, Items, Count));
      Inner_Similar (R0, Records, First, Count - 1, Cap, Count - 1, Count);
      pragma Assert (for all D in 0 .. Depth - 1 => Big (S0 (D)) <= Count - 1);
      Stack_Similar (R0, Records, First, Count - 1, Cap, S0, Depth);
      pragma Assert (Stack_Ok (Records, First, Scopes, Depth));
      pragma Assert (Open_Scopes (Records, Count, Scopes, Depth));
      pragma Assert (Ordered (Scopes, Depth));
      pragma Assert (Refs (Records, First, Count, Item_Count, Pool_Len));
   end After_Stop;

   procedure After_Unclose
     (R0         : Record_Array;
      Records    : Record_Array;
      First      : Big;
      Count      : Big;
      Items      : Item_Array;
      Item_Count : Big;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
   is
      pragma Unreferenced (P);
      T     : constant Big := Big (Scopes (Depth));
      Prior : constant Big := Before (R0, First, Items, Count);
   begin
      pragma Assert (T < Count and then T >= First);
      pragma Assert (Row_Similar (R0 (T), Records (T), Count - 1));
      pragma Assert (for all X in First .. Count - 1 => (if X /= T then Records (X) = R0 (X)));
      pragma Assert (Similar (R0, Records, First, Count - 1, Count - 1));
      Upto_Similar (R0, Records, First, Count - 1, Count - 1, Items, Pool, Count, Content, 0);
      pragma Assert (Top_Of (Scopes, Depth + 1, First) = T);
      pragma Assert (Inner (R0, First, Count - 1, Count) = T);
      pragma Assert (Live (R0 (T), Count));
      pragma Assert (Closes (R0 (T)));
      pragma Assert (not Closes (Records (T)));
      pragma Assert (Up (R0, First, T) = Top_Of (Scopes, Depth, First));
      pragma Assert (if Depth > 0 then Big (Scopes (Depth - 1)) < T);
      pragma Assert (Up (R0, First, T) < First or else Live (R0 (Up (R0, First, T)), Count));
      Pop_Step (R0, Records, First, T, Count, Count - 1, Content, Prior);
      Stack_Similar (R0, Records, First, Count - 1, Count - 1, Scopes, Depth);
      pragma Assert (for all D in 0 .. Depth - 1 => Big (Scopes (D)) /= T);
      pragma Assert (Open_Scopes (Records, Count, Scopes, Depth));
      pragma Assert (Refs (Records, First, Count, Item_Count, Pool_Len));
      pragma Assert (Top_Of (Scopes, Depth, First) = Inner (Records, First, Count - 1, Count));
   end After_Unclose;

   procedure Length_Pool
     (Has_Length : Boolean; Length_Dev : Span; P0 : Byte_Array; Pool : Byte_Array; PL0 : Big; Content : Byte_Array)
   is
      pragma Unreferenced (PL0, Content);
   begin
      if Has_Length then
         pragma Assert
           (for all X in Big range 0 .. Length_Word - 1 =>
              Pool (Big (Length_Dev.First) + X) = P0 (Big (Length_Dev.First) + X));
      end if;
   end Length_Pool;

end Lw.Heap_Frame_State;
