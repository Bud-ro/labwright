package body Lw.Sorting is

   procedure Swap (Order : in out U32_Array; Left : Big; Right : Big; Count : Big) with
     Pre  => Order'First = 0 and then Valid (Order, Count) and then Left in 0 .. Count - 1
       and then Right in 0 .. Count - 1,
     Post => Valid (Order, Count)
   is
      Held : constant U32 := Order (Left);
   begin
      Order (Left) := Order (Right);
      Order (Right) := Held;
   end Swap;

   procedure Sift_Down (Order : in out U32_Array; Key : U64_Array; Start : Big; Limit : Big; Count : Big) with
     Pre  => Order'First = 0 and then Key'First = 0 and then Valid (Order, Count) and then Count <= Key'Length
       and then Start in 0 .. Limit - 1
       and then Limit <= Count,
     Post => Valid (Order, Count)
   is
      Root  : Big := Start;
      Child : Big;
   begin
      loop
         pragma Loop_Invariant (Valid (Order, Count) and then Root in Start .. Limit - 1);
         pragma Loop_Variant (Increases => Root);
         Child := 2 * Root + 1;
         exit when Child >= Limit;
         if Child + 1 < Limit and then Before (Key, Order (Child), Order (Child + 1)) then
            Child := Child + 1;
         end if;
         exit when not Before (Key, Order (Root), Order (Child));
         Swap (Order, Root, Child, Count);
         Root := Child;
      end loop;
   end Sift_Down;

   procedure Sort (Order : in out U32_Array; Key : U64_Array; Count : Big) is
   begin
      for I in 0 .. Count - 1 loop
         Order (I) := U32 (I);
         pragma Loop_Invariant (for all J in 0 .. I => Big (Order (J)) = J);
      end loop;
      if Count < 2 then
         return;
      end if;
      for Start in reverse 0 .. Count / 2 - 1 loop
         pragma Loop_Invariant (Valid (Order, Count));
         Sift_Down (Order, Key, Start, Count, Count);
      end loop;
      for Last in reverse 1 .. Count - 1 loop
         pragma Loop_Invariant (Valid (Order, Count));
         Swap (Order, 0, Last, Count);
         Sift_Down (Order, Key, 0, Last, Count);
      end loop;
   end Sort;

   procedure Merge_Pass (From : U32_Array; To : in out U32_Array; Key : U64_Array; Count : Big; Width : Big) with
     Pre  => From'First = 0 and then To'First = 0 and then Key'First = 0 and then Count in 0 .. From'Length
       and then Count <= To'Length and then Count <= Key'Length and then Width in 1 .. Count
       and then (for all I in 0 .. Count - 1 => Big (From (I)) < Count),
     Post => (for all I in 0 .. Count - 1 => Big (To (I)) < Count)
   is
      Low  : Big := 0;
      Mid  : Big;
      High : Big;
      L    : Big;
      R    : Big;
   begin
      while Low < Count loop
         pragma Loop_Invariant (Low in 0 .. Count - 1 and then (for all I in 0 .. Low - 1 => Big (To (I)) < Count));
         pragma Loop_Variant (Increases => Low);
         Mid := Big'Min (Low + Width, Count);
         High := Big'Min (Mid + Width, Count);
         L := Low;
         R := Mid;
         for K in Low .. High - 1 loop
            pragma Loop_Invariant (L in Low .. Mid and then R in Mid .. High and then (L - Low) + (R - Mid) = K - Low
                                   and then (for all I in 0 .. K - 1 => Big (To (I)) < Count));
            if L < Mid and then (R = High or else not Before (Key, From (R), From (L))) then
               To (K) := From (L);
               L := L + 1;
            else
               To (K) := From (R);
               R := R + 1;
            end if;
         end loop;
         Low := High;
      end loop;
   end Merge_Pass;

   procedure Merge_Sort (Order : in out U32_Array; Spare : in out U32_Array; Key : U64_Array; Count : Big) is
      Width    : Big := 1;
      In_Spare : Boolean := False;
   begin
      for I in 0 .. Count - 1 loop
         Order (I) := U32 (I);
         pragma Loop_Invariant (for all J in 0 .. I => Big (Order (J)) = J);
      end loop;
      while Width < Count loop
         pragma Loop_Invariant (Width >= 1);
         pragma Loop_Invariant
           (if In_Spare then (for all I in 0 .. Count - 1 => Big (Spare (I)) < Count) else Valid (Order, Count));
         pragma Loop_Variant (Increases => Width);
         if In_Spare then
            Merge_Pass (Spare, Order, Key, Count, Width);
         else
            Merge_Pass (Order, Spare, Key, Count, Width);
         end if;
         In_Spare := not In_Spare;
         Width := 2 * Width;
      end loop;
      if In_Spare then
         for I in 0 .. Count - 1 loop
            Order (I) := Spare (I);
            pragma Loop_Invariant (for all J in 0 .. I => Big (Order (J)) < Count);
         end loop;
      end if;
   end Merge_Sort;

end Lw.Sorting;
