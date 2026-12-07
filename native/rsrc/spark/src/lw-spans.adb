package body Lw.Spans is

   Upper_First : constant U8 := Character'Pos ('A');
   Upper_Last : constant U8 := Character'Pos ('Z');
   Case_Gap : constant U8 := Character'Pos ('a') - Character'Pos ('A');

   function Lower (B : U8) return U8 is (if B in Upper_First .. Upper_Last then B + Case_Gap else B);

   function Same_Run (Pool : Byte_Array; A : Length; B : Length; Len : Length; Fold : Boolean) return Boolean is
      K : Length := 0;
   begin
      while K < Len loop
         pragma Loop_Invariant (K in 0 .. Len - 1);
         pragma Loop_Variant (Increases => K);
         if (if Fold then Lower (Pool (A + K)) /= Lower (Pool (B + K)) else Pool (A + K) /= Pool (B + K)) then
            return False;
         end if;
         K := K + 1;
      end loop;
      return True;
   end Same_Run;

   function Span_Is (Pool : Byte_Array; First : Length; Len : Length; Text : String; Fold : Boolean) return Boolean is
      Wanted : U8;
   begin
      if Len /= Text'Length then
         return False;
      end if;
      for K in Text'Range loop
         Wanted := U8 (Character'Pos (Text (K)));
         if (if Fold then Lower (Pool (First + Big (K) - 1)) /= Lower (Wanted) else Pool (First + Big (K) - 1) /= Wanted)
         then
            return False;
         end if;
      end loop;
      return True;
   end Span_Is;

   function Within (Pool : Byte_Array; S : Span) return Span is
      First : constant Length := Big (S.First);
      Len   : constant Length := Big (S.Len);
   begin
      if Fits (Pool'Length, First, Len) then
         return S;
      end if;
      return Empty;
   end Within;

   function Same_Bytes (Pool : Byte_Array; A : Span; B : Span; Fold : Boolean) return Boolean is
     (Pool'First = 0 and then A.Len = B.Len and then Same_Run (Pool, Big (A.First), Big (B.First), Big (A.Len), Fold));

   function Trimmed (Pool : Byte_Array; S : Span) return Span is
      Low   : constant Length := Big (S.First);
      High  : constant Length := Big (S.First) + Big (S.Len);
      First : Length := Low;
      Stop  : Length := High;
   begin
      while First < Stop and then Is_Space (Pool (First)) loop
         pragma Loop_Invariant (First in Low .. Stop - 1 and then Stop = High);
         pragma Loop_Variant (Increases => First);
         First := First + 1;
      end loop;
      while Stop > First and then Is_Space (Pool (Stop - 1)) loop
         pragma Loop_Invariant (Stop in First + 1 .. High and then First >= Low);
         pragma Loop_Variant (Decreases => Stop);
         Stop := Stop - 1;
      end loop;
      return (First => U32 (First), Len => U32 (Stop - First));
   end Trimmed;

end Lw.Spans;
