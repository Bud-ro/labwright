package body Lw.Oid_Index is

   procedure Build
     (Objects : Object_Row_Array; Count : Big; Key : in out U64_Array; Order, Spare : in out U32_Array)
   is
   begin
      for R in 0 .. Count - 1 loop
         Key (R) := U64 (Objects (R).Oid);
      end loop;
      Merge_Sort (Order, Spare, Key, Count);
   end Build;

   function Find (Key : U64_Array; Order : U32_Array; Count : Big; Oid : U32) return U32 is
      Low  : Big := 0;
      High : Big := Count;
      Mid  : Big;
   begin
      while Low < High loop
         pragma Loop_Invariant (0 <= Low and then Low < High and then High <= Count);
         pragma Loop_Variant (Decreases => High - Low);
         Mid := Low + (High - Low) / 2;
         if Key (Big (Order (Mid))) < U64 (Oid) then
            Low := Mid + 1;
         else
            High := Mid;
         end if;
      end loop;
      if Low < Count and then Key (Big (Order (Low))) = U64 (Oid) then
         return Order (Low);
      end if;
      return None;
   end Find;

end Lw.Oid_Index;
