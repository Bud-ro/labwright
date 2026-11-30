package body Lw.Keyed is

   procedure Sift_Down (Items : in out Pairs; Root : Offset; Size : Offset) with
     Pre => Size <= Items'Length and then Root < Size
   is
      Parent : Offset := Root;
      Child  : Offset;
      Held   : Pair;
   begin
      loop
         pragma Loop_Invariant (Parent < Size);
         pragma Loop_Variant (Increases => Parent);
         exit when Parent >= Size / 2;
         Child := 2 * Parent + 1;
         if Child + 1 < Size and then Items (Child).Key < Items (Child + 1).Key then
            Child := Child + 1;
         end if;
         exit when Items (Child).Key <= Items (Parent).Key;
         Held := Items (Parent);
         Items (Parent) := Items (Child);
         Items (Child) := Held;
         Parent := Child;
      end loop;
   end Sift_Down;

   procedure Sort (Items : in out Pairs) is
      Size : constant Offset := Items'Length;
      Held : Pair;
   begin
      for Root in reverse 0 .. Size / 2 - 1 loop
         Sift_Down (Items, Root, Size);
      end loop;
      for Last in reverse 1 .. Size - 1 loop
         Held := Items (0);
         Items (0) := Items (Last);
         Items (Last) := Held;
         Sift_Down (Items, 0, Last);
      end loop;
   end Sort;

   function Lower_Bound (Items : Pairs; Key : U32) return Offset is
      Low  : Offset := 0;
      High : Offset := Items'Length;
      Mid  : Offset;
   begin
      while Low < High loop
         pragma Loop_Invariant (High <= Items'Length);
         pragma Loop_Variant (Decreases => High - Low);
         Mid := Low + (High - Low) / 2;
         if Items (Mid).Key < Key then
            Low := Mid + 1;
         else
            High := Mid;
         end if;
      end loop;
      return Low;
   end Lower_Bound;

end Lw.Keyed;
