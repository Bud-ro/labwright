with Lw.Rows; use Lw.Rows;

package body Lw.Type_Views is

   Error_Cluster_Flag : constant U32 := 1;
   Error_Members      : constant := 3;

   function Resolve (All_Types : Type_Array; Row : Big) return Big is
      At_Row : Big := Row;
   begin
      for Hop in Big range 1 .. All_Types'Length loop
         pragma Loop_Invariant (At_Row in 0 .. All_Types'Length - 1);
         if All_Types (At_Row).Shape /= Lw.Types.Code (Typedef) or else Big (All_Types (At_Row).B) >= All_Types'Length then
            return At_Row;
         end if;
         At_Row := Big (All_Types (At_Row).B);
      end loop;
      return At_Row;
   end Resolve;

   function Has_Members (T : Type_Row) return Boolean is
     (T.Shape = Lw.Types.Code (Cluster) or else T.Shape = Lw.Types.Code (Func));

   function Member_Bound (All_Types : Type_Array; Words : Word_Array) return Length is
      N : Length := 0;
      T : Type_Row;
   begin
      for I in All_Types'Range loop
         T := All_Types (Resolve (All_Types, I));
         if Has_Members (T) and then Big (T.Words_First) + Big (T.Words_Count) <= Words'Length then
            if Big (T.Words_Count) > Length'Last - N then
               return Length'Last;
            end if;
            N := N + Big (T.Words_Count);
         end if;
      end loop;
      return N;
   end Member_Bound;

   function Indexed (Pools : Pool_Array; Row : Big; Index : U32) return U32 is
   begin
      for P of Pools loop
         if Row >= Big (P.Types_First) and then Row - Big (P.Types_First) < Big (P.Types_Count) + Big (P.Nested_Count) then
            if Index < P.Types_Count and then Big (P.Types_First) + Big (Index) < U32_Last then
               return U32 (Big (P.Types_First) + Big (Index));
            end if;
            return None;
         end if;
      end loop;
      return None;
   end Indexed;

   function Code_Of (All_Types : Type_Array; Member : U32) return U8 is
     (All_Types (Resolve (All_Types, Big (Member))).Code)
   with Pre => All_Types'First = 0 and then Big (Member) < All_Types'Length;

   function Error_Cluster (All_Types : Type_Array; Code : U8; Members : Type_Member_Row_Array) return Boolean is
     (All_Types'First = 0 and then Code = Code_Value (Cluster_Code) and then Members'Length = Error_Members
      and then (for all M of Members => M.Type_Of /= None and then Big (M.Type_Of) < All_Types'Length)
      and then Code_Of (All_Types, Members (Members'First).Type_Of) in Code_Value (Boolean_U16) | Code_Value (Boolean_Code)
      and then Code_Of (All_Types, Members (Members'First + 1).Type_Of) = Code_Value (Lw.Types.I32)
      and then Code_Of (All_Types, Members (Members'First + 2).Type_Of) = Code_Value (String_Code));

   procedure Build
     (All_Types   : Type_Array;
      Words       : Word_Array;
      Pools       : Pool_Array;
      Views       : in out Type_View_Row_Array;
      Members     : in out Type_Member_Row_Array;
      Member_Made : out Length;
      Ok          : out Boolean)
   is
      R     : Big;
      T     : Type_Row;
      First : Length;
   begin
      Member_Made := 0;
      Ok := True;
      for I in All_Types'Range loop
         pragma Loop_Invariant (Member_Made <= Members'Length);
         R := Resolve (All_Types, I);
         T := All_Types (R);
         First := Member_Made;
         Views (I) := (Resolved => U32 (R), Element => None, Members_First => U32 (First), Members_Count => 0, Flags => 0);
         if T.Shape = Lw.Types.Code (Array_Shape) then
            Views (I).Element := Indexed (Pools, R, T.A);
         elsif Has_Members (T) and then Big (T.Words_First) + Big (T.Words_Count) <= Words'Length then
            if Big (T.Words_Count) > Members'Length - Member_Made then
               Ok := False;
               return;
            end if;
            for K in 0 .. Big (T.Words_Count) - 1 loop
               pragma Loop_Invariant (Member_Made = First + K);
               Members (Member_Made) := (Type_Of => Indexed (Pools, R, Words (Big (T.Words_First) + K).Value));
               Member_Made := Member_Made + 1;
            end loop;
            Views (I).Members_Count := T.Words_Count;
            if Error_Cluster (All_Types, T.Code, Members (First .. Member_Made - 1)) then
               Views (I).Flags := Error_Cluster_Flag;
            end if;
         end if;
      end loop;
   end Build;

end Lw.Type_Views;
