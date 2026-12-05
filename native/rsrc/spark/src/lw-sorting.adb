package body Lw.Sorting is

   procedure Swap (Order : in out Words; Left : Big; Right : Big; Count : Big) with
     Pre  => Valid (Order, Count) and then Left in 0 .. Count - 1 and then Right in 0 .. Count - 1,
     Post => Valid (Order, Count)
   is
      Held : constant U32 := Order (Left);
   begin
      Order (Left) := Order (Right);
      Order (Right) := Held;
   end Swap;

   procedure Sift_Down (Order : in out Words; Key : Keys; Start : Big; Limit : Big; Count : Big) with
     Pre  => Valid (Order, Count) and then Count <= Key'Length and then Start in 0 .. Limit - 1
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

   procedure Sort (Order : in out Words; Key : Keys; Count : Big) is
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

   procedure Swap_Marks (Marks : in out Extent_Table; Left : Big; Right : Big) with
     Pre => Left in Marks'Range and then Right in Marks'Range
   is
      Held : constant Extent_Row := Marks (Left);
   begin
      Marks (Left) := Marks (Right);
      Marks (Right) := Held;
   end Swap_Marks;

   procedure Sift_Marks (Marks : in out Extent_Table; Start : Big; Limit : Big) with
     Pre => Start in 0 .. Limit - 1 and then Limit <= Marks'Length
   is
      Root  : Big := Start;
      Child : Big;
   begin
      loop
         pragma Loop_Invariant (Root in Start .. Limit - 1);
         pragma Loop_Variant (Increases => Root);
         Child := 2 * Root + 1;
         exit when Child >= Limit;
         if Child + 1 < Limit and then Before (Marks (Child), Marks (Child + 1)) then
            Child := Child + 1;
         end if;
         exit when not Before (Marks (Root), Marks (Child));
         Swap_Marks (Marks, Root, Child);
         Root := Child;
      end loop;
   end Sift_Marks;

   procedure Sort_Extents (Marks : in out Extent_Table; Count : Big) is
   begin
      if Count < 2 then
         return;
      end if;
      for Start in reverse 0 .. Count / 2 - 1 loop
         Sift_Marks (Marks, Start, Count);
      end loop;
      for Last in reverse 1 .. Count - 1 loop
         Swap_Marks (Marks, 0, Last);
         Sift_Marks (Marks, 0, Last);
      end loop;
   end Sort_Extents;

end Lw.Sorting;
