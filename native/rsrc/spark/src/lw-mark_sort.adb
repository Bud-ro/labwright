package body Lw.Mark_Sort is

   Count_Bits : constant := 32;
   Max_Passes : constant := Count_Bits + 1;

   function Run_End (A : Extent_Array; From : Length; Count : Length) return Length with
     Pre  => A'First = 0 and then From < Count and then Count <= A'Length,
     Post => Run_End'Result in From + 1 .. Count
   is
      Stop : Length := From + 1;
   begin
      while Stop < Count and then not Before (A (Stop), A (Stop - 1)) loop
         pragma Loop_Invariant (Stop in From + 1 .. Count - 1);
         pragma Loop_Variant (Increases => Stop);
         Stop := Stop + 1;
      end loop;
      return Stop;
   end Run_End;

   procedure Merge (From : Extent_Array; To : in out Extent_Array; Low : Length; Mid : Length; High : Length) with
     Pre => From'First = 0 and then To'First = 0 and then Low < Mid and then Mid < High and then High <= From'Length and then High <= To'Length
   is
      L : Length := Low;
      R : Length := Mid;
      K : Length := Low;
   begin
      while K < High loop
         pragma Loop_Invariant (L in Low .. Mid and then R in Mid .. High and then K = L + R - Mid);
         pragma Loop_Variant (Increases => K);
         if L < Mid and then (R = High or else not Before (From (R), From (L))) then
            To (K) := From (L);
            L := L + 1;
         else
            To (K) := From (R);
            R := R + 1;
         end if;
         K := K + 1;
      end loop;
   end Merge;

   procedure Copy (From : Extent_Array; To : in out Extent_Array; Low : Length; High : Length) with
     Pre => From'First = 0 and then To'First = 0 and then Low <= High and then High <= From'Length and then High <= To'Length
   is
   begin
      for K in Low .. High - 1 loop
         To (K) := From (K);
      end loop;
   end Copy;

   procedure Merge_Pass (From : Extent_Array; To : in out Extent_Array; Count : Length; Runs : out Length) with
     Pre  => From'First = 0 and then To'First = 0 and then Count > 0 and then Count <= From'Length and then Count <= To'Length,
     Post => Runs in 1 .. Count
   is
      I    : Length := 0;
      Mid  : Length;
      Stop : Length;
   begin
      Runs := 0;
      while I < Count loop
         pragma Loop_Invariant (Runs <= I);
         pragma Loop_Variant (Increases => I);
         Mid := Run_End (From, I, Count);
         if Mid = Count then
            Copy (From, To, I, Count);
            Stop := Count;
         else
            Stop := Run_End (From, Mid, Count);
            Merge (From, To, I, Mid, Stop);
         end if;
         Runs := Runs + 1;
         I := Stop;
      end loop;
   end Merge_Pass;

   procedure Sort (Marks : in out Extent_Array; Spare : in out Extent_Array; Count : Length) is
      Runs     : Length;
      In_Spare : Boolean := False;
   begin
      if Count < 2 or else Run_End (Marks, 0, Count) = Count then
         return;
      end if;
      for Pass in 1 .. Max_Passes loop
         if In_Spare then
            Merge_Pass (Spare, Marks, Count, Runs);
         else
            Merge_Pass (Marks, Spare, Count, Runs);
         end if;
         In_Spare := not In_Spare;
         exit when Runs = 1;
      end loop;
      if In_Spare then
         Copy (Spare, Marks, 0, Count);
      end if;
   end Sort;

end Lw.Mark_Sort;
