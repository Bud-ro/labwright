package body Lw.Heap_Frame_State is

   procedure After_Close
     (R0       : Record_Table;
      Records  : Record_Table;
      First    : Big;
      Count    : Big;
      Items    : Item_Table;
      Item_Count : Big;
      Pool     : Bytes;
      Pool_Len : Big;
      Scopes   : Words;
      Depth    : Big;
      Content  : Bytes;
      P        : Big)
   is
      pragma Unreferenced (P);
      T     : constant Big := Big (Scopes (Depth));
      Prior : constant Big := Before (R0, First, Items, Count);
   begin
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

   procedure After_Append
     (R0         : Record_Table;
      Records    : Record_Table;
      First      : Big;
      Count      : Big;
      I0         : Item_Table;
      Items      : Item_Table;
      IC0        : Big;
      Item_Count : Big;
      P0         : Bytes;
      Pool       : Bytes;
      PL0        : Big;
      Pool_Len   : Big;
      S0         : Words;
      Scopes     : Words;
      D0         : Big;
      Depth      : Big;
      Content    : Bytes;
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
         pragma Assert (Ordered (Scopes, Depth));
      else
         pragma Assert (Inner (Records, First, Count, Count + 1) = Top_Of (S0, D0, First));
         pragma Assert (Stack_Ok (Records, First, Scopes, Depth));
      end if;
      pragma Assert (Open_Scopes (Records, Count + 1, Scopes, Depth));
      pragma Assert (Refs (Records, First, Count + 1, Item_Count, Pool_Len));
   end After_Append;

   procedure After_Stop
     (Records    : Record_Table;
      First      : Big;
      Count      : Big;
      I0         : Item_Table;
      Items      : Item_Table;
      IC0        : Big;
      Item_Count : Big;
      P0         : Bytes;
      Pool       : Bytes;
      PL0        : Big;
      Pool_Len   : Big;
      Scopes     : Words;
      Depth      : Big;
      Content    : Bytes;
      P          : Big)
   is
      pragma Unreferenced (Scopes, Depth, P);
   begin
      Upto_Tables (Records, First, I0, Items, P0, Pool, IC0, PL0, Count, Content, 0);
      pragma Assert (Refs (Records, First, Count, Item_Count, Pool_Len));
   end After_Stop;

   procedure After_Unclose
     (R0         : Record_Table;
      Records    : Record_Table;
      First      : Big;
      Count      : Big;
      Items      : Item_Table;
      Item_Count : Big;
      Pool       : Bytes;
      Pool_Len   : Big;
      Scopes     : Words;
      Depth      : Big;
      Content    : Bytes;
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
     (Has_Length : Boolean; Length_Dev : Span; P0 : Bytes; Pool : Bytes; PL0 : Big; Content : Bytes)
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
