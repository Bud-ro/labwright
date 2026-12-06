with Lw.Graph_Ids; use Lw.Graph_Ids;
with Lw.Geometry;  use Lw.Geometry;

package body Lw.Place_Heap is

   function Single_Op (Class : U16) return Boolean is
     (Of_Class (Class, Build_Array) or else Of_Class (Class, Bundle) or else Of_Class (Class, Concatenate_Strings)
      or else Of_Class (Class, Index_Array) or else Of_Class (Class, Compound_Arithmetic)
      or else Of_Class (Class, Format_Into_String) or else Of_Class (Class, Merge_Errors)
      or else Of_Class (Class, Replace_Array_Subset));

   function Icon_Key_Known (Objects : Object_Row_Array; Facts : Facts_Array; R : Big) return Boolean is
     (Facts (R).Prim_Res.Known or else Single_Op (Class_Of (Objects, R)));

   procedure Put (L : in out Heap_Item_Array; N : in out Length; Item : Heap_Item; Limit : Big) with
     Pre  => L'First = 0 and then N <= Limit and then Limit <= L'Length,
     Post => N <= Limit + 1 and then N >= N'Old
   is
   begin
      if N < L'Length then
         L (N) := Item;
         N := N + 1;
      end if;
   end Put;

   procedure Build_Lists
     (Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Drawn     : Flag_Array;
      Cover_L   : in out Heap_Item_Array;
      Icon_L    : in out Heap_Item_Array;
      Furn_L    : in out Heap_Item_Array;
      Shell_L   : in out Heap_Item_Array;
      N         : out Counts)
   is
      B     : Maybe_Rect;
      Item  : Heap_Item;
      Class : U16;
   begin
      N := [others => 0];
      for R in Objects'Range loop
         pragma Loop_Invariant (for all K in List_Kind => N (K) <= R);
         B := Bounds_Of (Objects, R);
         if In_Diagram (Objects, R) and then B.Known then
            Item := (Box => B.Box, Object => U32 (R), Range_Of => Facts (R).Range_Of);
            Class := Class_Of (Objects, R);
            if Of_Class (Class, Chrome_Part) or else Of_Class (Class, Numeric_Display) then
               Put (Furn_L, N (Furniture), Item, R);
            end if;
            if Drawn (R) then
               if Role_Of (Objects, R) = Code (Node_Role) and then Positive_Box (B.Box) then
                  Put (Cover_L, N (Cover), Item, R);
               end if;
               if Icon_Key_Known (Objects, Facts, R) then
                  Put (Icon_L, N (Icons), Item, R);
               end if;
               if Of_Class (Class, Array_Control) then
                  Put (Shell_L, N (Shells), Item, R);
               end if;
            end if;
         end if;
      end loop;
   end Build_Lists;

   procedure Advance (L : Heap_Item_Array; Count : Length; Range_Of : U32; S : out Segment) is
      Len : constant Big := Count;
   begin
      S := (First => 0, Stop => 0);
      while S.First < Len and then L (S.First).Range_Of /= Range_Of loop
         pragma Loop_Variant (Increases => S.First);
         S.First := S.First + 1;
      end loop;
      S.Stop := S.First;
      while S.Stop < Len and then L (S.Stop).Range_Of = Range_Of loop
         pragma Loop_Invariant (S.Stop >= S.First and then S.Stop < Len);
         pragma Loop_Variant (Increases => S.Stop);
         S.Stop := S.Stop + 1;
      end loop;
   end Advance;

   function Is_Icon (Icon_L : Heap_Item_Array; S : Segment; R : Maybe_Rect) return Boolean is
     (R.Known and then (for some K in S.First .. S.Stop - 1 => Icon_L (K).Box = R.Box));

   function Contains (Outer : Rect; Inner : Rect) return Boolean is
     (Outer.Left <= Inner.Left and then Outer.Top <= Inner.Top and then Outer.Right >= Inner.Right
      and then Outer.Bottom >= Inner.Bottom);

   function Largest_Container_Area (Objects : Object_Row_Array; Shell : Big; Part : Rect) return Area_Value with
     Pre => Has_Row (Objects, Shell)
   is
      Best : Area_Value := -1;
      B    : Maybe_Rect;
      Stop : constant Big := Child_End (Objects, Shell);
      C    : Big := Shell + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > Shell and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Chrome_Part) then
            B := Bounds_Of (Objects, C);
            if B.Known and then Contains (B.Box, Part) then
               Best := Big'Max (Best, Area (B.Box));
            end if;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return Best;
   end Largest_Container_Area;

   function Is_Wrap (Objects : Object_Row_Array; Shell : Big; W : Big) return Boolean is
      Wrap : constant Maybe_Rect := Bounds_Of (Objects, W);
      B    : Maybe_Rect;
      Stop : constant Big := Child_End (Objects, Shell);
      C    : Big := Shell + 1;
   begin
      if not Of_Class (Class_Of (Objects, W), Chrome_Part) or else not Wrap.Known then
         return False;
      end if;
      while C < Stop loop
         pragma Loop_Invariant (C > Shell and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         B := Bounds_Of (Objects, C);
         if B.Known then
            if C /= W and then Of_Class (Class_Of (Objects, C), Chrome_Part) and then Contains (B.Box, Wrap.Box)
              and then not Contains (Wrap.Box, B.Box)
            then
               return False;
            end if;
            if Of_Class (Class_Of (Objects, C), Numeric) and then Contains (Wrap.Box, B.Box)
              and then Area (Wrap.Box) < Largest_Container_Area (Objects, Shell, B.Box)
            then
               return False;
            end if;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return True;
   end Is_Wrap;

end Lw.Place_Heap;
