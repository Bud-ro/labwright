package body Lw.Type_Reading is

   Typedef_Depth : constant := 8;
   Void_Code : constant U8 := 16#00#;
   Cluster_Code : constant U8 := 16#50#;
   Refnum_Code : constant U8 := 16#70#;
   Type_Def_Code : constant U8 := 16#f1#;
   Boolean_Code : constant U8 := 16#21#;
   I32_Code : constant U8 := 16#03#;
   String_Code : constant U8 := 16#30#;
   Error_Members : constant := 3;
   Class_Instance : constant U32 := 16#1e#;

   function Is_Typedef (Types : Type_Table; Row : U32) return Boolean is
     (Types (Big (Row)).Code = Type_Def_Code and then Types (Big (Row)).Shape = Code (Typedef))
   with Pre => Valid (Types, Row);

   function Is_Array (Types : Type_Table; Row : U32) return Boolean is
     (Valid (Types, Row) and then Types (Big (Row)).Shape = Code (Array_Shape));

   function Indexed (Pools : Pool_Table; Row : U32; Index_Of : U32) return U32 is
   begin
      for P of Pools loop
         if Big (Row) >= Big (P.Types_First)
           and then Big (Row) < Big (P.Types_First) + Big (P.Types_Count) + Big (P.Nested_Count)
         then
            if Index_Of < P.Types_Count and then Big (P.Types_First) + Big (Index_Of) < Big (None) then
               return P.Types_First + Index_Of;
            end if;
            return None;
         end if;
      end loop;
      return None;
   end Indexed;

   function Element (Types : Type_Table; Pools : Pool_Table; Row : U32) return U32 is
     (if Is_Array (Types, Row) then Indexed (Pools, Row, Types (Big (Row)).A) else None);

   function Through (Types : Type_Table; Start : U32) return U32 is
      Row : U32 := Start;
   begin
      for Step in 1 .. Typedef_Depth loop
         if not Valid (Types, Row) then
            return None;
         end if;
         if not Is_Typedef (Types, Row) then
            return Row;
         end if;
         Row := Types (Big (Row)).B;
      end loop;
      return None;
   end Through;

   function Says (Types : Type_Table; Start : U32) return Boolean is
     (Through (Types, Start) /= None and then Code_Of (Types, Through (Types, Start)) /= Void_Code);

   function Cluster_Base (Types : Type_Table; Start : U32) return U32 is
      Row : U32 := Start;
   begin
      for Step in 1 .. Typedef_Depth loop
         if not Valid (Types, Row) then
            return None;
         end if;
         if Code_Of (Types, Row) = Cluster_Code then
            return Row;
         end if;
         if not Is_Typedef (Types, Row) then
            return None;
         end if;
         Row := Types (Big (Row)).B;
      end loop;
      return None;
   end Cluster_Base;

   function In_Pool (Pool : Bytes; S : Span) return Boolean is (Fits (Pool'Length, Big (S.First), Big (S.Len)));

   function Label (Pool : Bytes; Types : Type_Table; Start : U32) return Span is
      Row : U32 := Start;
   begin
      for Step in 1 .. Typedef_Depth loop
         if not Valid (Types, Row) then
            return Empty;
         end if;
         if Types (Big (Row)).Has_Label /= 0 then
            return (if In_Pool (Pool, Types (Big (Row)).Label) then Types (Big (Row)).Label else Empty);
         end if;
         if not Is_Typedef (Types, Row) then
            return Empty;
         end if;
         Row := Types (Big (Row)).B;
      end loop;
      return Empty;
   end Label;

   function Same_Bytes (Pool : Bytes; A : Span; B : Span) return Boolean is
   begin
      if A.Len /= B.Len then
         return False;
      end if;
      for K in 0 .. Big (A.Len) - 1 loop
         pragma Assert (Big (A.First) + K < Pool'Length and then Big (B.First) + K < Pool'Length);
         if Pool (Big (A.First) + K) /= Pool (Big (B.First) + K) then
            return False;
         end if;
      end loop;
      return True;
   end Same_Bytes;

   function Text_At (Pool : Bytes; Texts : Text_Table; At_Row : Big) return Span is
     (if At_Row in 0 .. Texts'Length - 1 and then In_Pool (Pool, Texts (At_Row).Content) then Texts (At_Row).Content
      else Empty)
   with Post => In_Pool (Pool, Text_At'Result);

   function Same_Texts (Pool : Bytes; Types : Type_Table; Texts : Text_Table; A : U32; B : U32) return Boolean is
      X, Y : Type_Row;
   begin
      if not Valid (Types, A) or else not Valid (Types, B) then
         return False;
      end if;
      X := Types (Big (A));
      Y := Types (Big (B));
      if X.Texts_Count /= Y.Texts_Count then
         return False;
      end if;
      for I in 0 .. Big (X.Texts_Count) - 1 loop
         if not Same_Bytes (Pool, Text_At (Pool, Texts, Big (X.Texts_First) + I),
                            Text_At (Pool, Texts, Big (Y.Texts_First) + I))
         then
            return False;
         end if;
      end loop;
      return True;
   end Same_Texts;

   function Word_At (Words : Word_Table; At_Row : Big) return U32 is
     (if At_Row in 0 .. Words'Length - 1 then Words (At_Row).Value else None);

   function Members_Agree
     (Pool : Bytes; Types : Type_Table; Pools : Pool_Table; Words : Word_Table; A : U32; B : U32; Labels : Boolean)
      return Boolean
   is
      X : constant U32 := Cluster_Base (Types, A);
      Y : constant U32 := Cluster_Base (Types, B);
      P, Q : U32;
   begin
      if X = None or else Y = None then
         return X = Y;
      end if;
      if Types (Big (X)).Words_Count /= Types (Big (Y)).Words_Count then
         return False;
      end if;
      for K in 0 .. Big (Types (Big (X)).Words_Count) - 1 loop
         P := Indexed (Pools, X, Word_At (Words, Big (Types (Big (X)).Words_First) + K));
         Q := Indexed (Pools, Y, Word_At (Words, Big (Types (Big (Y)).Words_First) + K));
         if (P = None) /= (Q = None) then
            return False;
         end if;
         if P /= None then
            if not Valid (Types, P) or else not Valid (Types, Q) then
               return False;
            end if;
            if Code_Of (Types, P) /= Code_Of (Types, Q) then
               return False;
            end if;
            if Labels and then not Same_Bytes (Pool, Label (Pool, Types, P), Label (Pool, Types, Q)) then
               return False;
            end if;
         end if;
      end loop;
      return True;
   end Members_Agree;

   function Same_Descriptor
     (Pool : Bytes; Types : Type_Table; Pools : Pool_Table; Words : Word_Table; A : U32; B : U32) return Boolean
   is
   begin
      if A = B then
         return True;
      end if;
      if not Valid (Types, A) or else not Valid (Types, B) then
         return False;
      end if;
      if Code_Of (Types, A) /= Code_Of (Types, B)
        or else not Same_Bytes (Pool, Label (Pool, Types, A), Label (Pool, Types, B))
      then
         return False;
      end if;
      return Code_Of (Types, A) /= Cluster_Code or else Members_Agree (Pool, Types, Pools, Words, A, B, True);
   end Same_Descriptor;

   function Error_Code (K : Big) return U8 is (case K is when 0 => Boolean_Code, when 1 => I32_Code, when others => String_Code);

   function Error_Cluster (Types : Type_Table; Pools : Pool_Table; Words : Word_Table; Row : U32) return Boolean is
      Base : constant U32 := Cluster_Base (Types, Row);
      P    : U32;
   begin
      if Base = None or else Types (Big (Base)).Words_Count /= Error_Members then
         return False;
      end if;
      for K in Big range 0 .. Error_Members - 1 loop
         P := Indexed (Pools, Base, Word_At (Words, Big (Types (Big (Base)).Words_First) + K));
         if not Valid (Types, P) or else Code_Of (Types, P) /= Error_Code (K) then
            return False;
         end if;
      end loop;
      return True;
   end Error_Cluster;

   function Is_Refnum (Types : Type_Table; Row : U32) return Boolean is
     (Valid (Types, Row) and then Code_Of (Types, Row) = Refnum_Code);

   function Names_Class (Types : Type_Table; Row : U32) return Boolean is
     (Is_Refnum (Types, Row) and then Types (Big (Row)).A = Class_Instance and then Types (Big (Row)).Texts_Count /= 0);

   function Refnum_Dims (Types : Type_Table; Pools : Pool_Table; Row : U32) return U32 is
      Own : constant U32 := Through (Types, Row);
   begin
      if Own = None then
         return No_Dims;
      end if;
      if Is_Refnum (Types, Own) then
         return 0;
      end if;
      if not Is_Array (Types, Own) then
         return No_Dims;
      end if;
      return (if Is_Refnum (Types, Through (Types, Element (Types, Pools, Row))) then Dims (Types, Own) else No_Dims);
   end Refnum_Dims;

end Lw.Type_Reading;
