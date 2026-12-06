with Lw.Rows;  use Lw.Rows;
with Lw.Types; use Lw.Types;

package Lw.Type_Reading with
  Pure,
  Always_Terminates
is

   function Valid (Types : Type_Table; Row : U32) return Boolean is (Row /= None and then Big (Row) < Types'Length);

   function Code_Of (Types : Type_Table; Row : U32) return U8 is (Types (Big (Row)).Code)
   with Pre => Valid (Types, Row);

   function Is_Array (Types : Type_Table; Row : U32) return Boolean;

   function Dims (Types : Type_Table; Row : U32) return U32 is (Types (Big (Row)).Words_Count)
   with Pre => Valid (Types, Row);

   function Element (Types : Type_Table; Pools : Pool_Table; Row : U32) return U32;

   function Indexed (Pools : Pool_Table; Row : U32; Index_Of : U32) return U32;

   function Through (Types : Type_Table; Start : U32) return U32 with
     Post => Through'Result = None or else Valid (Types, Through'Result);

   function Says (Types : Type_Table; Start : U32) return Boolean;

   function Cluster_Base (Types : Type_Table; Start : U32) return U32 with
     Post => Cluster_Base'Result = None or else Valid (Types, Cluster_Base'Result);

   function Label (Pool : Bytes; Types : Type_Table; Start : U32) return Span with
     Post => Fits (Pool'Length, Big (Label'Result.First), Big (Label'Result.Len));

   function Same_Bytes (Pool : Bytes; A : Span; B : Span) return Boolean with
     Pre => Fits (Pool'Length, Big (A.First), Big (A.Len)) and then Fits (Pool'Length, Big (B.First), Big (B.Len));

   function Same_Texts (Pool : Bytes; Types : Type_Table; Texts : Text_Table; A : U32; B : U32) return Boolean;

   function Members_Agree
     (Pool : Bytes; Types : Type_Table; Pools : Pool_Table; Words : Word_Table; A : U32; B : U32; Labels : Boolean)
      return Boolean;

   function Same_Descriptor
     (Pool : Bytes; Types : Type_Table; Pools : Pool_Table; Words : Word_Table; A : U32; B : U32) return Boolean;

   function Error_Cluster (Types : Type_Table; Pools : Pool_Table; Words : Word_Table; Row : U32) return Boolean;

   function Is_Refnum (Types : Type_Table; Row : U32) return Boolean;

   function Names_Class (Types : Type_Table; Row : U32) return Boolean;

   No_Dims : constant U32 := None;

   function Refnum_Dims (Types : Type_Table; Pools : Pool_Table; Row : U32) return U32;

end Lw.Type_Reading;
