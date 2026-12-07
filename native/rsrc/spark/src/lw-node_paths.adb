with Lw.Octets;      use Lw.Octets;
with Lw.Graph_Ids;   use Lw.Graph_Ids;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Link_Paths;

package body Lw.Node_Paths is

   Path_Fixed : constant := 12;
   Path_Head : constant := 8;
   Path_Count_At : constant := 10;
   Path_Magic : constant U32 := 16#5054_4830#;
   Word : constant := 4;
   Count_At : constant := 2;
   Components_At : constant := 4;
   Printable_First : constant U8 := 16#20#;
   Printable_End : constant U8 := 16#7f#;

   function Library_Path (Records : Record_Array; Pool : Byte_Array; Rec_Row : U32) return Span is
      At_Byte : Big;
      Len     : Big;
      Stop    : Big;
      Name    : Big;
      Result  : Span;
   begin
      if Rec_Row = None or else Big (Rec_Row) >= Records'Length then
         return Empty;
      end if;
      At_Byte := Big (Records (Big (Rec_Row)).Value);
      Len := Big (Records (Big (Rec_Row)).Extent);
      if not Fits (Pool'Length, At_Byte, Len) or else Len <= Path_Fixed or else Be32 (Pool, At_Byte) /= Path_Magic
        or else Be16 (Pool, At_Byte + Path_Count_At) = 0
      then
         return Empty;
      end if;
      Stop := Path_Head + Big'Min (Big (Be32 (Pool, At_Byte + Word)), Len - Path_Head);
      pragma Assert (Stop in Path_Head .. Len);
      Name := Big (Pool (At_Byte + Path_Fixed));
      if Name > Len - Path_Fixed - 1 then
         return Empty;
      end if;
      for K in 0 .. Name - 1 loop
         if Pool (At_Byte + Path_Fixed + 1 + K) < Printable_First or else Pool (At_Byte + Path_Fixed + 1 + K) >= Printable_End
         then
            return Empty;
         end if;
      end loop;
      Result := (First => U32 (At_Byte + Path_Head), Len => U32 (Stop - Path_Head));
      pragma Assert (Big (Result.First) = At_Byte + Path_Head and then Big (Result.Len) = Stop - Path_Head);
      return Result;
   end Library_Path;

   function Is_Foreign_Call (Objects : Object_Row_Array; R : Big) return Boolean is
     (In_Diagram (Objects, R) and then Of_Class (Objects (R).Class_Code, Call_Library)
      and then Objects (R).Role = Code (Node_Role));

   function Component_Count (Pool : Byte_Array; S : Span) return Length is
      At_Byte : constant Big := Big (S.First);
      Len     : constant Big := Big (S.Len);
      Pos     : Big := Components_At;
      Count   : Big;
      N       : Length := 0;
   begin
      if Len < Components_At then
         return 0;
      end if;
      Count := Big (Be16 (Pool, At_Byte + Count_At));
      for I in 1 .. Count loop
         pragma Loop_Invariant (Pos in Components_At .. Len and then N < I);
         if Pos >= Len or else Pos + 1 + Big (Pool (At_Byte + Pos)) > Len then
            return 0;
         end if;
         Pos := Pos + 1 + Big (Pool (At_Byte + Pos));
         N := N + 1;
      end loop;
      return N;
   end Component_Count;

   function Count_Parts (Records : Record_Array; Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array)
      return Length
   is
      N    : Length := 0;
      Path : Span;
      K    : Length;
   begin
      for R in Objects'Range loop
         if Is_Foreign_Call (Objects, R) and then Facts (R).Library /= None then
            Path := Library_Path (Records, Pool, Facts (R).Library);
            if Path.Len /= 0 then
               K := Component_Count (Pool, Path);
               if K > Length'Last - N then
                  return Length'Last;
               end if;
               N := N + K;
            end if;
         end if;
      end loop;
      return N;
   end Count_Parts;

   procedure Append_Parts
     (Records : Record_Array;
      Pool    : Byte_Array;
      Objects : Object_Row_Array;
      Facts   : Facts_Array;
      Texts   : in out Text_Array;
      P       : in out Lw.Path_Parts.Part_State;
      Paths   : out Lw.Path_Parts.Node_Path_Array)
   is
      Path  : Span;
      Base  : Lw.Link_Paths.Path_Base;
      First : Length;
   begin
      Paths := [others => (Parts_First => 0, Parts_Count => 0, Base => Lw.Link_Paths.Code (Lw.Link_Paths.Other_Base))];
      for R in Objects'Range loop
         pragma Loop_Invariant (P.Made <= Texts'Length);
         if Is_Foreign_Call (Objects, R) and then Facts (R).Library /= None then
            Path := Library_Path (Records, Pool, Facts (R).Library);
            if Path.Len /= 0 then
               First := P.Made;
               Lw.Path_Parts.Decode (Pool, Path, Texts, P, Base);
               Paths (R) := (Parts_First => U32 (First), Parts_Count => U32 (P.Made - First),
                             Base => Lw.Link_Paths.Code (Base));
            end if;
         end if;
      end loop;
   end Append_Parts;

end Lw.Node_Paths;
