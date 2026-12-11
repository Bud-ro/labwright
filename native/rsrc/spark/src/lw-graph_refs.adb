package body Lw.Graph_Refs is

   function Find (Objects : Object_Row_Array; Key : U64_Array; Order : U32_Array; Oid : U32) return Maybe_Row is
      T : constant U32 := Lw.Oid_Index.Find (Key, Order, Objects'Length, Oid);
   begin
      if T = None then
         return No_Row;
      end if;
      return Big (T);
   end Find;

   function Find_Near
     (Objects : Object_Row_Array; Facts : Facts_Array; Key : U64_Array; Order : U32_Array; R : Big; Oid : U32)
      return Maybe_Row
   is
      T : constant Maybe_Row := Find (Objects, Key, Order, Oid);
   begin
      if T = No_Row or else Facts (T).Range_Of /= Facts (R).Range_Of then
         return No_Row;
      end if;
      return T;
   end Find_Near;

   function Ref_Stop (Facts : Facts_Array; Ref_Rows : U32_Array; R : Big) return Big is
     (Big'Min (Big (Facts (R).Ref_End), Ref_Rows'Length))
   with
     Pre  => Facts'First = 0 and then R in 0 .. Facts'Length - 1,
     Post => Ref_Stop'Result <= Ref_Rows'Length;

   procedure First_Ref
     (Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array; R : Big; Kind : U32;
      Found : out Boolean; Oid : out U32)
   is
      Stop : constant Big := Ref_Stop (Facts, Ref_Rows, R);
      K    : Big;
   begin
      Found := False;
      Oid := 0;
      for P in Big (Facts (R).Ref_First) .. Stop - 1 loop
         K := Big (Ref_Rows (P));
         if K < References'Length and then References (K).Kind = Kind then
            Found := True;
            Oid := References (K).Target_Oid;
            return;
         end if;
      end loop;
   end First_Ref;

   function Has_Ref
     (Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array; R : Big; Kind : U32; Oid : U32)
      return Boolean
   is
      Stop : constant Big := Ref_Stop (Facts, Ref_Rows, R);
      K    : Big;
   begin
      for P in Big (Facts (R).Ref_First) .. Stop - 1 loop
         K := Big (Ref_Rows (P));
         if K < References'Length and then References (K).Kind = Kind and then References (K).Target_Oid = Oid then
            return True;
         end if;
      end loop;
      return False;
   end Has_Ref;

end Lw.Graph_Refs;
