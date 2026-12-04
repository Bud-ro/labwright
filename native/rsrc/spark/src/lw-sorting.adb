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

end Lw.Sorting;
