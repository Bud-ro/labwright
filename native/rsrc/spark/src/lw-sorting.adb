package body Lw.Sorting is

   procedure Swap (Order : in out Words; Left : Index; Right : Index; Count : Big) with
     Pre  => Valid (Order, Count) and then Left < Order'Length and then Right < Order'Length,
     Post => Valid (Order, Count)
   is
      Held : constant U32 := Order (Left);
   begin
      Order (Left) := Order (Right);
      Order (Right) := Held;
   end Swap;

   procedure Sift_Down (Order : in out Words; Key : Keys; Start : Index; Limit : Big) with
     Pre  => Valid (Order, Key'Length) and then Start < Limit and then Limit <= Order'Length,
     Post => Valid (Order, Key'Length)
   is
      Root  : Index := Start;
      Child : Big;
   begin
      loop
         pragma Loop_Invariant (Valid (Order, Key'Length) and then Root >= Start and then Root < Limit);
         pragma Loop_Variant (Increases => Root);
         Child := 2 * Root + 1;
         exit when Child >= Limit;
         if Child + 1 < Limit and then Before (Key, Order (Child), Order (Child + 1)) then
            Child := Child + 1;
         end if;
         exit when not Before (Key, Order (Root), Order (Child));
         Swap (Order, Root, Child, Key'Length);
         Root := Child;
      end loop;
   end Sift_Down;

   procedure Sort (Order : in out Words; Key : Keys) is
      Count : constant Big := Order'Length;
   begin
      if Count < 2 then
         return;
      end if;
      for Start in reverse 0 .. Count / 2 - 1 loop
         pragma Loop_Invariant (Valid (Order, Key'Length));
         Sift_Down (Order, Key, Start, Count);
      end loop;
      for Last in reverse 1 .. Count - 1 loop
         pragma Loop_Invariant (Valid (Order, Key'Length));
         Swap (Order, 0, Last, Key'Length);
         Sift_Down (Order, Key, 0, Last);
      end loop;
   end Sort;

end Lw.Sorting;
