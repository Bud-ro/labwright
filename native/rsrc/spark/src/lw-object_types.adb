with Lw.Derived_Tags;
with Lw.Heap_Ids;     use Lw.Heap_Ids;

package body Lw.Object_Types is

   Produced_Id     : constant U32 := 1608;

   function Kind_Of_Data (Code : U8) return Boolean is
     (Code in Code_Value (I8) .. Code_Value (Complex_Ext) | Code_Value (Enum_U8) .. Code_Value (Enum_U32)
            | Code_Value (Boolean_Code) | Code_Value (String_Code) | Code_Value (C_String)
            | Code_Value (Pascal_String) | Code_Value (Sub_String) | Code_Value (Path) | Code_Value (Cluster_Code)
            | Code_Value (Array_Code) | Code_Value (Sub_Array) | Code_Value (Array_Data_Pointer)
            | Code_Value (Refnum_Code));

   function Informative (O : Object_Row) return Boolean is
     (O.Carries_Basis = Code (Evidence_Basis)
      or else (O.Carries_Basis = Code (Type_Basis) and then Kind_Of_Data (O.Carries)));

   function Type_Join (Sections : Section_Array; Pools : Pool_Array; Heap_Types : Heap_Types_Array) return Join is
      None_Join : constant Join := (Resolvable => False, Base => 0, Pool => (others => 0));
      Has_D     : Boolean := False;
      Has_P     : Boolean := False;
      D         : Heap_Types_Row := (Rest => (0, 0), others => 0);
      P         : Type_Pool_Row := (others => 0);
   begin
      for S of Sections loop
         if S.Tag = Lw.Derived_Tags.Dthp and then not Has_D then
            if S.Body_Table /= Code (T_Heap_Types) or else Big (S.Head) >= Heap_Types'Length then
               return None_Join;
            end if;
            D := Heap_Types (Big (S.Head));
            Has_D := True;
         end if;
         if S.Tag = Lw.Derived_Tags.Vctp and then not Has_P then
            if S.Body_Table /= Code (T_Type_Pool) or else Big (S.Head) >= Pools'Length then
               return None_Join;
            end if;
            P := Pools (Big (S.Head));
            Has_P := True;
         end if;
      end loop;
      if not Has_D or else not Has_P or else D.Form /= 0 or else P.Types_Count = 0 or else P.Top_Count = 0 then
         return None_Join;
      end if;
      return (Resolvable => True, Base => Big (D.B) - First_Heap_Type, Pool => P);
   end Type_Join;

   function Resolve (J : Join; Words : Word_Array; Idx : U32) return U32 is
      Ti  : Big;
      Pi  : U32;
      Row : Big;
   begin
      if not J.Resolvable then
         return None;
      end if;
      Ti := J.Base + Big (Idx);
      if Ti < 0 or else Ti >= Big (J.Pool.Top_Count) or else Big (J.Pool.Top_First) + Ti >= Words'Length then
         return None;
      end if;
      Pi := Words (Big (J.Pool.Top_First) + Ti).Value;
      Row := Big (J.Pool.Types_First) + Big (Pi);
      if Pi >= J.Pool.Types_Count or else Row >= U32_Last then
         return None;
      end if;
      return U32 (Row);
   end Resolve;

   procedure Evidence_Code (Seen : Evidence_Set; Found : out U8; Known : out Boolean) is
   begin
      Found := 0;
      Known := True;
      if Seen (Foreign) then
         Found := Code_Value (Function_Code);
      elsif Seen (Path_Evidence) then
         Found := Code_Value (Path);
      elsif Seen (Items) then
         Found := Code_Value (Enum_U16);
      elsif Seen (Numeric_Evidence) then
         Found := (if Seen (Integer_Evidence) then Code_Value (Lw.Types.I32) else Code_Value (Dbl));
      else
         Known := False;
      end if;
   end Evidence_Code;

   procedure Carry (O : in out Object_Row; Seen : Evidence_Set; Types : Type_Array) with
     Pre => Types'First = 0
    is
      Typed : constant Boolean := O.Type_Of /= None and then Big (O.Type_Of) < Types'Length;
      Found : U8;
      Known : Boolean;
   begin
      Evidence_Code (Seen, Found, Known);
      if Typed and then Kind_Of_Data (Types (Big (O.Type_Of)).Code) then
         O.Carries := Types (Big (O.Type_Of)).Code;
         O.Carries_Basis := Code (Type_Basis);
      elsif Known then
         O.Carries := Found;
         O.Carries_Basis := Code (Evidence_Basis);
      elsif Typed then
         O.Carries := Types (Big (O.Type_Of)).Code;
         O.Carries_Basis := Code (Type_Basis);
      end if;
   end Carry;

   procedure Set_Types
     (Objects : in out Object_Row_Array;
      Work    : Work_Array;
      Count   : Big;
      J       : Join;
      Words   : Word_Array;
      Types   : Type_Array)
   is
   begin
      for R in 0 .. Count - 1 loop
         if J.Resolvable and then Work (R).Type_Desc.Known then
            Objects (R).Type_Of := Resolve (J, Words, Work (R).Type_Desc.Value);
         end if;
         Carry (Objects (R), Work (R).Seen, Types);
      end loop;
   end Set_Types;

   procedure Follow_Dco
     (Objects : in out Object_Row_Array;
      Work    : Work_Array;
      Stop    : Big;
      Key     : U64_Array;
      Order   : U32_Array;
      Count   : Big)
   is
      T : U32;
   begin
      for R in 0 .. Stop - 1 loop
         if not Work (R).Type_Desc.Known and then Work (R).Dco.Known then
            T := Find (Key, Order, Count, Work (R).Dco.Value);
            if T /= None then
               if Objects (Big (T)).Type_Of /= None then
                  Objects (R).Type_Of := Objects (Big (T)).Type_Of;
               end if;
               if Informative (Objects (Big (T))) then
                  Objects (R).Carries := Objects (Big (T)).Carries;
                  Objects (R).Carries_Basis := Objects (Big (T)).Carries_Basis;
               end if;
            end if;
         end if;
      end loop;
   end Follow_Dco;

   procedure Produced (Objects : in out Object_Row_Array; Work : Work_Array; Count : Big) is
      P : U32;
   begin
      for R in 0 .. Count - 1 loop
         P := Objects (R).Parent;
         if P /= None and then Big (P) < Count and then not Informative (Objects (R))
           and then Objects (R).Role = Code (Terminal_Role) and then not Has (Objects (R).Flags, Sink_Flag)
           and then not Has (Objects (R).Flags, Input_Flag) and then Work (Big (P)).Primitive.Known
           and then Work (Big (P)).Primitive.Value = Produced_Id
         then
            Objects (R).Carries := Code_Value (U8_Code);
            Objects (R).Carries_Basis := Code (Catalogue_Basis);
         end if;
      end loop;
   end Produced;

   procedure Targets (Refs : in out Reference_Row_Array; Ref_Count : Big; Key : U64_Array; Order : U32_Array; Count : Big) is
   begin
      for R in 0 .. Ref_Count - 1 loop
         Refs (R).Target := Find (Key, Order, Count, Refs (R).Target_Oid);
      end loop;
   end Targets;

end Lw.Object_Types;
