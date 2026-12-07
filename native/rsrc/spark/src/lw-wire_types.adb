with Lw.Graph_Query;  use Lw.Graph_Query;
with Lw.Type_Reading; use Lw.Type_Reading;
with Lw.Wire_Work;    use Lw.Wire_Work;

package body Lw.Wire_Types is

   Parent_Steps : constant := 2;
   Cluster_Code : constant U8 := 16#50#;
   Cluster_Variant_Code : constant U8 := 16#51#;
   Refnum_Code : constant U8 := 16#70#;
   Typed_Refnum_Code : constant U8 := 16#71#;
   Untyped_Code : constant U8 := 16#ff#;

   subtype List_Slot is Big range 0 .. Max_Ends - 1;
   subtype List_Count is Big range 0 .. Max_Ends;

   type Row_List is array (List_Slot) of Big;

   type End_List is record
      Rows : Row_List;
      N    : List_Count;
   end record;

   function Fits_Objects (Objects : Object_Row_Array; L : End_List) return Boolean is
     (for all K in 0 .. L.N - 1 => Has_Row (Objects, L.Rows (K)));

   procedure Add (Objects : Object_Row_Array; L : in out End_List; Raw : U32) with
     Pre  => Objects'First = 0 and then Fits_Objects (Objects, L),
     Post => Fits_Objects (Objects, L)
   is
   begin
      if Raw = None or else Big (Raw) >= Objects'Length or else L.N = Max_Ends then
         return;
      end if;
      for K in 0 .. L.N - 1 loop
         if L.Rows (K) = Big (Raw) then
            return;
         end if;
      end loop;
      L.Rows (L.N) := Big (Raw);
      L.N := L.N + 1;
   end Add;

   function Type_Of (Objects : Object_Row_Array; R : Big) return U32 is (Objects (R).Type_Of)
   with Pre => Has_Row (Objects, R);

   function Cluster_Of
     (Types : Type_Array; Pools : Pool_Array; Objects : Object_Row_Array; E : Big; In_Array : Boolean) return U32
   with
     Pre => Types'First = 0 and then Pools'First = 0 and then Has_Row (Objects, E)
   is
      Row   : Maybe_Row := E;
      Own   : U32;
      Level : U32;
      Elem  : U32;
   begin
      for Step in 0 .. Parent_Steps - 1 loop
         if Row = No_Row then
            return None;
         end if;
         Own := Type_Of (Objects, Row);
         Level := (if In_Array then Element (Types, Pools, Own) else Own);
         if Cluster_Base (Types, Level) /= None then
            return (if In_Array then Own else Level);
         end if;
         if not In_Array and then Step = 0 and then Is_Array (Types, Own) and then Dims (Types, Own) = 1 then
            Elem := Element (Types, Pools, Own);
            if Cluster_Base (Types, Elem) /= None then
               return Elem;
            end if;
         end if;
         Row := Parent_Of (Objects, Row);
      end loop;
      return None;
   end Cluster_Of;

   function Level_Of (Types : Type_Array; Pools : Pool_Array; Row : U32; In_Array : Boolean) return U32 is
     (if In_Array then Element (Types, Pools, Row) else Row) with
     Pre => Types'First = 0 and then Pools'First = 0;

   function Read_Cluster
     (Pool : Byte_Array; Types : Type_Array; Pools : Pool_Array; Words : Word_Array; Objects : Object_Row_Array;
      L    : End_List; In_Array : Boolean) return Reading
   with
     Pre => Pool'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Objects'First = 0 and then Fits_Objects (Objects, L)
   is
      Result : Reading := (None, False);
      R      : U32;
   begin
      for K in 0 .. L.N - 1 loop
         R := Cluster_Of (Types, Pools, Objects, L.Rows (K), In_Array);
         if R /= None then
            if Result.Type_Of = None then
               Result.Type_Of := R;
            elsif not (Level_Of (Types, Pools, Result.Type_Of, In_Array) = Level_Of (Types, Pools, R, In_Array)
                       or else Members_Agree (Pool, Types, Pools, Words, Level_Of (Types, Pools, Result.Type_Of, In_Array),
                                              Level_Of (Types, Pools, R, In_Array), False))
            then
               Result.Disagree := True;
            end if;
         end if;
      end loop;
      return Result;
   end Read_Cluster;

   function Parts_Dims (Types : Type_Array; Pools : Pool_Array; Objects : Object_Row_Array; L : End_List) return U32
   with
     Pre => Types'First = 0 and then Pools'First = 0 and then Objects'First = 0 and then Fits_Objects (Objects, L)
   is
      Answer : U32 := No_Dims;
      D      : U32;
      C      : Big;
      Stop   : Big;
   begin
      for K in 0 .. L.N - 1 loop
         Stop := Child_End (Objects, L.Rows (K));
         C := L.Rows (K) + 1;
         while C < Stop loop
            pragma Loop_Invariant (C > L.Rows (K) and then C < Objects'Length);
            pragma Loop_Variant (Increases => C);
            D := Refnum_Dims (Types, Pools, Type_Of (Objects, C));
            if D /= No_Dims then
               if Answer /= No_Dims and then Answer /= D then
                  return No_Dims;
               end if;
               Answer := D;
            end if;
            C := Child_End (Objects, C);
         end loop;
      end loop;
      if Answer /= No_Dims then
         return Answer;
      end if;
      for K in 0 .. L.N - 1 loop
         if Refnum_Dims (Types, Pools, Type_Of (Objects, L.Rows (K))) = 0 then
            return 0;
         end if;
      end loop;
      return No_Dims;
   end Parts_Dims;

   type Class_Hit is record
      Found   : Boolean;
      Own     : U32;
      Class   : U32;
   end record;

   function Class_At
     (Types : Type_Array; Pools : Pool_Array; Objects : Object_Row_Array; R : Big; In_Array : Boolean) return Class_Hit
   with
     Pre => Types'First = 0 and then Pools'First = 0 and then Has_Row (Objects, R)
   is
      Own   : constant U32 := Type_Of (Objects, R);
      Level : constant U32 :=
        (if In_Array then (if Element (Types, Pools, Own) /= None then Element (Types, Pools, Own) else Own) else Own);
      Class : constant U32 := Through (Types, Level);
   begin
      return (Found => Names_Class (Types, Class), Own => Own, Class => Class);
   end Class_At;

   function Class_Of
     (Types : Type_Array; Pools : Pool_Array; Objects : Object_Row_Array; E : Big; In_Array : Boolean) return Class_Hit
   with
     Pre => Types'First = 0 and then Pools'First = 0 and then Has_Row (Objects, E)
   is
      Hit  : Class_Hit := Class_At (Types, Pools, Objects, E, In_Array);
      Stop : constant Big := Child_End (Objects, E);
      C    : Big := E + 1;
   begin
      while not Hit.Found and then C < Stop loop
         pragma Loop_Invariant (C > E and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         Hit := Class_At (Types, Pools, Objects, C, In_Array);
         C := Child_End (Objects, C);
      end loop;
      return Hit;
   end Class_Of;

   function Dims_Row
     (Types : Type_Array; Pools : Pool_Array; Objects : Object_Row_Array; L : End_List; Recorded : U32; D : U32)
      return U32
   with
     Pre => Types'First = 0 and then Pools'First = 0 and then Objects'First = 0 and then Fits_Objects (Objects, L)
   is
      C    : Big;
      Stop : Big;
   begin
      if D = No_Dims then
         return None;
      end if;
      if Recorded = No_Dims then
         for K in 0 .. L.N - 1 loop
            Stop := Child_End (Objects, L.Rows (K));
            C := L.Rows (K) + 1;
            while C < Stop loop
               pragma Loop_Invariant (C > L.Rows (K) and then C < Objects'Length);
               pragma Loop_Variant (Increases => C);
               if Refnum_Dims (Types, Pools, Type_Of (Objects, C)) = D then
                  return Type_Of (Objects, C);
               end if;
               C := Child_End (Objects, C);
            end loop;
         end loop;
      end if;
      for K in 0 .. L.N - 1 loop
         if Refnum_Dims (Types, Pools, Type_Of (Objects, L.Rows (K))) = D then
            return Type_Of (Objects, L.Rows (K));
         end if;
      end loop;
      return None;
   end Dims_Row;

   function Read_Refnum
     (Pool : Byte_Array; Types : Type_Array; Pools : Pool_Array; Texts : Text_Array; Objects : Object_Row_Array;
      L    : End_List; Recorded : U32) return Reading
   with
     Pre => Pool'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Texts'First = 0 and then Objects'First = 0 and then Fits_Objects (Objects, L)
   is
      D        : constant U32 := (if Recorded /= No_Dims then Recorded else Parts_Dims (Types, Pools, Objects, L));
      In_Array : constant Boolean := D /= No_Dims and then D > 0;
      First    : Class_Hit := (False, None, None);
      Found    : Class_Hit;
      Disagree : Boolean := False;
   begin
      for K in 0 .. L.N - 1 loop
         Found := Class_Of (Types, Pools, Objects, L.Rows (K), In_Array);
         if Found.Found then
            if First.Found then
               if not Same_Texts (Pool, Types, Texts, First.Class, Found.Class) then
                  Disagree := True;
               end if;
            else
               First := Found;
            end if;
         end if;
      end loop;
      if First.Found then
         return (First.Own, Disagree);
      end if;
      return (Dims_Row (Types, Pools, Objects, L, Recorded, D), False);
   end Read_Refnum;

   function Read_Scalar
     (Pool : Byte_Array; Types : Type_Array; Pools : Pool_Array; Words : Word_Array; Objects : Object_Row_Array;
      L    : End_List) return Reading
   with
     Pre => Pool'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Objects'First = 0 and then Fits_Objects (Objects, L)
   is
      Result : Reading := (None, False);
      First  : U32 := None;
      Own    : U32;
      Base   : U32;
   begin
      for K in 0 .. L.N - 1 loop
         Own := Type_Of (Objects, L.Rows (K));
         Base := Through (Types, Own);
         if Base /= None and then not Is_Array (Types, Base) and then Says (Types, Base) then
            if First = None then
               First := Base;
               Result.Type_Of := Own;
            elsif not Same_Descriptor (Pool, Types, Pools, Words, First, Base) then
               Result.Disagree := True;
            end if;
         end if;
      end loop;
      return Result;
   end Read_Scalar;

   function Matching
     (Types : Type_Array; Pools : Pool_Array; Objects : Object_Row_Array; L : End_List; Code : U8; In_Array : Boolean)
      return U32
   with
     Pre => Types'First = 0 and then Pools'First = 0 and then Objects'First = 0 and then Fits_Objects (Objects, L)
   is
      Own  : U32;
      Base : U32;
   begin
      for K in 0 .. L.N - 1 loop
         Own := Type_Of (Objects, L.Rows (K));
         Base := Through (Types, (if In_Array then Element (Types, Pools, Own) else Own));
         if Base /= None and then Code_Of (Types, Base) = Code then
            return Own;
         end if;
      end loop;
      return None;
   end Matching;

   function Read
     (Pool : Byte_Array; Types : Type_Array; Pools : Pool_Array; Words : Word_Array; Texts : Text_Array;
      Objects : Object_Row_Array; W : Wire_Row; L : End_List) return Reading
   with
     Pre => Pool'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Objects'First = 0 and then Fits_Objects (Objects, L)
   is
      Recorded : constant U32 :=
        (if (W.Known and Bit (Dimensions_Known)) /= 0 then U32 (W.Dimensions) else No_Dims);
      In_Array : constant Boolean := Recorded /= No_Dims and then Recorded > 0;
   begin
      if W.Type_Code = Cluster_Code or else W.Type_Code = Cluster_Variant_Code then
         return Read_Cluster (Pool, Types, Pools, Words, Objects, L, In_Array);
      elsif W.Type_Code = Refnum_Code or else W.Type_Code = Typed_Refnum_Code then
         return Read_Refnum (Pool, Types, Pools, Texts, Objects, L, Recorded);
      elsif W.Type_Code = Untyped_Code then
         return Read_Scalar (Pool, Types, Pools, Words, Objects, L);
      end if;
      return (Matching (Types, Pools, Objects, L, W.Type_Code, In_Array), False);
   end Read;

   function Wire_Type
     (Pool    : Byte_Array;
      Types   : Type_Array;
      Pools   : Pool_Array;
      Words   : Word_Array;
      Texts   : Text_Array;
      Objects : Object_Row_Array;
      W       : Wire_Row;
      Ends    : Wire_End_Row_Array) return Reading
   is
      L : End_List := (Rows => [others => 0], N => 0);
   begin
      if (W.Known and Bit (Type_Code_Known)) = 0 then
         return (None, False);
      end if;
      if W.Source /= None and then W.Source >= W.Ends_First and then Big (W.Source - W.Ends_First) < Ends'Length then
         Add (Objects, L, Ends (Ends'First + Big (W.Source - W.Ends_First)).Object);
      end if;
      for E of Ends loop
         pragma Loop_Invariant (Fits_Objects (Objects, L));
         Add (Objects, L, E.Object);
      end loop;
      return Read (Pool, Types, Pools, Words, Texts, Objects, W, L);
   end Wire_Type;

   function End_Type
     (Pool    : Byte_Array;
      Types   : Type_Array;
      Pools   : Pool_Array;
      Words   : Word_Array;
      Texts   : Text_Array;
      Objects : Object_Row_Array;
      W       : Wire_Row;
      E       : Wire_End_Row) return U32
   is
      L : End_List := (Rows => [others => 0], N => 0);
   begin
      if (W.Known and Bit (Type_Code_Known)) = 0 or else E.Object = None then
         return None;
      end if;
      Add (Objects, L, E.Object);
      return Read (Pool, Types, Pools, Words, Texts, Objects, W, L).Type_Of;
   end End_Type;

end Lw.Wire_Types;
