package body Lw.Heap_Frame_Lemmas is

   procedure Record_Similar (R1 : Record_Row; R2 : Record_Row; Items : Item_Array; Pool : Byte_Array; B : Byte_Array; At_Offset : Big)
   is
      pragma Unreferenced (Pool);
   begin
      pragma Assert (Has (R1.Form, Wide_Oid) = Has (R2.Form, Wide_Oid));
      pragma Assert (Has (R1.Form, Short_List) = Has (R2.Form, Short_List));
      pragma Assert (Has (R1.Form, Long_Length) = Has (R2.Form, Long_Length));
      pragma Assert (Has (R1.Form, Flag_Set) = Has (R2.Form, Flag_Set));
      pragma Assert (Has (R1.Form, Bare_Oid) = Has (R2.Form, Bare_Oid));
      pragma Assert (Has (R1.Form, Void_Oid) = Has (R2.Form, Void_Oid));
      pragma Assert (Is_Wide (R1.Value, R1.Form) = Is_Wide (R2.Value, R2.Form));
      pragma Assert (Held_Size (R1) = Held_Size (R2));
      pragma Assert (Length_Width_Of (R1) = Length_Width_Of (R2));
      pragma Assert (Counted_Head_Len (R1) = Counted_Head_Len (R2));
      if Is_Shape (R1.Shape) and then (if Shape_Of (R1.Shape) = List then List_Fits (R1, Items)) then
         pragma Assert (Size (R1, Items) = Size (R2, Items));
      end if;
      if At_Offset in 0 .. U32_Last then
         pragma Assert (Count_Encodes (R1, B, At_Offset) = Count_Encodes (R2, B, At_Offset));
      end if;
      pragma Assert (Number_Lead (R1) = Number_Lead (R2));
   end Record_Similar;

   procedure Inner_Similar (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big; J : Big; K : Big)
   is
      X : Big;
   begin
      if J < First then
         return;
      end if;
      pragma Assert (Row_Similar (R1 (J), R2 (J), Kmax));
      pragma Assert (Live (R1 (J), K) = Live (R2 (J), K));
      if Live (R1 (J), K) then
         return;
      end if;
      Inner_Similar (R1, R2, First, Hi, Kmax, J - 1, J);
      X := Inner (R1, First, J - 1, J);
      Inner_Similar (R1, R2, First, Hi, Kmax, X, K);
   end Inner_Similar;

   procedure Pops_Similar
     (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big; J : Big; K : Big; B : Byte_Array;
      At_Offset : Big)
   is
      X : Big;
   begin
      if J < First then
         return;
      end if;
      pragma Assert (Row_Similar (R1 (J), R2 (J), Kmax));
      pragma Assert (Live (R1 (J), K) = Live (R2 (J), K));
      if Live (R1 (J), K) then
         return;
      end if;
      pragma Assert (R1 (J).Scope_End = R2 (J).Scope_End and then R1 (J).Form = R2 (J).Form);
      pragma Assert (Closes (R1 (J)) = Closes (R2 (J)));
      Inner_Similar (R1, R2, First, Hi, Kmax, J - 1, J);
      X := Up (R1, First, J);
      pragma Assert (X = Up (R2, First, J));
      if Closes (R1 (J)) then
         Pops_Similar (R1, R2, First, Hi, Kmax, X, K, B, At_Offset + Pair_Len);
      else
         Pops_Similar (R1, R2, First, Hi, Kmax, X, K, B, At_Offset);
      end if;
   end Pops_Similar;

   procedure Upto_Similar
     (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big; Items : Item_Array; Pool : Byte_Array;
      I : Big; B : Byte_Array; Base : Big)
   is
   begin
      if I <= First then
         return;
      end if;
      Upto_Similar (R1, R2, First, Hi, Kmax, Items, Pool, I - 1, B, Base);
      Pops_Similar
        (R1, R2, First, Hi, Kmax, I - 2, I - 1, B, Base + Before (R1, First, Items, I - 1));
      pragma Assert (Row_Similar (R1 (I - 1), R2 (I - 1), Kmax));
      Record_Similar
        (R1 (I - 1), R2 (I - 1), Items, Pool, B, Base + Rec_At (R1, First, Items, I - 1));
      pragma Assert (Rec_At (R1, First, Items, I - 1) = Rec_At (R2, First, Items, I - 1));
   end Upto_Similar;

   procedure Items_Tables
     (Items1 : Item_Array; Items2 : Item_Array; First : Big; Count : Big; B : Byte_Array; At_Offset : Big)
   with
     Pre  => Items1'First = 0 and then Items2'First = 0 and then B'First = 0 and then First >= 0
       and then Count in 0 .. Max_Items and then First + Count <= Items1'Length
       and then Items1'Length = Items2'Length and then At_Offset in 0 .. 2 * U32_Last
       and then (for all X in First .. First + Count - 1 => Items1 (X) = Items2 (X)),
     Post => Items_Size (Items1, First, Count) = Items_Size (Items2, First, Count)
       and then Items_Encode (Items1, First, Count, B, At_Offset) = Items_Encode (Items2, First, Count, B, At_Offset),
     Subprogram_Variant => (Decreases => Count)
   is
   begin
      if Count > 0 then
         Items_Tables (Items1, Items2, First, Count - 1, B, At_Offset);
      end if;
   end Items_Tables;

   procedure Record_Tables
     (Rec : Record_Row; Items1 : Item_Array; Items2 : Item_Array; Pool1 : Byte_Array; Pool2 : Byte_Array; Item_Count : Big;
      Pool_Len : Big; B : Byte_Array; At_Offset : Big)
   is
      pragma Unreferenced (Item_Count, Pool_Len);
   begin
      if Rec.Shape = Code (List) and then List_Fits (Rec, Items1) then
         Items_Tables (Items1, Items2, Big (Rec.Value), Big (Rec.Extent), B, 0);
      end if;
      if Rec.Shape = Code (List) and then List_Fits (Rec, Items1) and then At_Offset in 0 .. U32_Last then
         Items_Tables (Items1, Items2, Big (Rec.Value), Big (Rec.Extent), B, At_Offset + List_Tag_At);
         pragma Assert
           (for all X in 0 .. Big (Rec.Extent) - 1 => Items1 (Big (Rec.Value) + X) = Items2 (Big (Rec.Value) + X));
         pragma Assert
           (if Has (Rec.Form, Short_List) and then Fits (B'Length, At_Offset, List_Items_At + Short_Item_Len * Big (Rec.Extent))
            then Short_Items_Encode (Rec, Items1, B, At_Offset) = Short_Items_Encode (Rec, Items2, B, At_Offset));
         pragma Assert (List_Encodes (Rec, Items1, B, At_Offset) = List_Encodes (Rec, Items2, B, At_Offset));
      end if;
      if Rec.Shape = Code (Counted) then
         pragma Assert
           (for all X in 0 .. Big (Rec.Extent) - 1 => Pool1 (Big (Rec.Value) + X) = Pool2 (Big (Rec.Value) + X));
      end if;
   end Record_Tables;

   procedure Upto_Tables
     (Records : Record_Array; First : Big; Items1 : Item_Array; Items2 : Item_Array; Pool1 : Byte_Array; Pool2 : Byte_Array;
      Item_Count : Big; Pool_Len : Big; I : Big; B : Byte_Array; Base : Big)
   is
   begin
      if I <= First then
         return;
      end if;
      Upto_Tables (Records, First, Items1, Items2, Pool1, Pool2, Item_Count, Pool_Len, I - 1, B, Base);
      Record_Tables
        (Records (I - 1), Items1, Items2, Pool1, Pool2, Item_Count, Pool_Len, B,
         Base + Rec_At (Records, First, Items1, I - 1));
      pragma Assert (Rec_At (Records, First, Items1, I - 1) = Rec_At (Records, First, Items2, I - 1));
   end Upto_Tables;

   procedure Pop_Step
     (R1 : Record_Array; R2 : Record_Array; First : Big; T : Big; I : Big; J : Big; B : Byte_Array; At_Offset : Big)
   is
      X : Big;
   begin
      pragma Assert (Similar (R1, R2, First, I - 1, I - 1));
      Inner_Similar (R1, R2, First, I - 1, I - 1, T - 1, T);
      pragma Assert (Up (R2, First, T) = Up (R1, First, T));
      if J = T then
         pragma Assert (not Live (R2 (T), I));
         pragma Assert (Pops_Len (R1, First, T, I) = 0);
         pragma Assert (Inner (R2, First, Up (R2, First, T), I) = Up (R1, First, T));
         pragma Assert (Pops_Len (R2, First, Up (R2, First, T), I) = 0);
         return;
      end if;
      pragma Assert (not Live (R1 (J), I) and then R1 (J) = R2 (J));
      Inner_Similar (R1, R2, First, I - 1, I - 1, J - 1, J);
      X := Up (R1, First, J);
      pragma Assert (X = Up (R2, First, J));
      pragma Assert (Inner (R1, First, X, I) = T);
      if Closes (R1 (J)) then
         Pop_Step (R1, R2, First, T, I, X, B, At_Offset + Pair_Len);
      else
         Pop_Step (R1, R2, First, T, I, X, B, At_Offset);
      end if;
   end Pop_Step;

   procedure Without_Unclosed (F : U8) is
      G : constant U8 := F and not Bit (Unclosed);
   begin
      pragma Assert (Has (G, Long_Length) = Has (F, Long_Length));
      pragma Assert (Has (G, Wide_Oid) = Has (F, Wide_Oid));
      pragma Assert (Has (G, Opcode) = Has (F, Opcode));
      pragma Assert (Has (G, Flag_Set) = Has (F, Flag_Set));
      pragma Assert (Has (G, Short_List) = Has (F, Short_List));
      pragma Assert (Has (G, Bare_Oid) = Has (F, Bare_Oid));
      pragma Assert (Has (G, Void_Oid) = Has (F, Void_Oid));
      pragma Assert (not Has (G, Unclosed));
   end Without_Unclosed;

   procedure With_Unclosed (F : U8) is
      G : constant U8 := With_Bit (F, Unclosed, True);
   begin
      pragma Assert (G = F + Bit (Unclosed));
      pragma Assert (Has (G, Long_Length) = Has (F, Long_Length));
      pragma Assert (Has (G, Wide_Oid) = Has (F, Wide_Oid));
      pragma Assert (Has (G, Opcode) = Has (F, Opcode));
      pragma Assert (Has (G, Flag_Set) = Has (F, Flag_Set));
      pragma Assert (Has (G, Short_List) = Has (F, Short_List));
      pragma Assert (Has (G, Bare_Oid) = Has (F, Bare_Oid));
      pragma Assert (Has (G, Void_Oid) = Has (F, Void_Oid));
      pragma Assert (Has (G, Unclosed));
   end With_Unclosed;

   procedure Stack_Similar
     (R1 : Record_Array; R2 : Record_Array; First : Big; Hi : Big; Kmax : Big; Scopes : U32_Array; Depth : Big)
   is
   begin
      for D in 0 .. Depth - 1 loop
         Inner_Similar (R1, R2, First, Hi, Kmax, Big (Scopes (D)) - 1, Big (Scopes (D)));
         pragma Assert (Row_Similar (R1 (Big (Scopes (D))), R2 (Big (Scopes (D))), Kmax));
         pragma Loop_Invariant
           (for all E in 0 .. D =>
              Up (R1, First, Big (Scopes (E))) = Up (R2, First, Big (Scopes (E)))
              and then Opens (R2 (Big (Scopes (E))).Shape));
      end loop;
   end Stack_Similar;

end Lw.Heap_Frame_Lemmas;
