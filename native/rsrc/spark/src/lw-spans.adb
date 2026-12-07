package body Lw.Spans is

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
