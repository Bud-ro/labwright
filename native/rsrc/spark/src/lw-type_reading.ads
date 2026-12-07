with Lw.Rows;  use Lw.Rows;
with Lw.Types; use Lw.Types;

package Lw.Type_Reading with
  Pure,
  Always_Terminates
is

   function Valid (Types : Type_Array; Row : U32) return Boolean is (Types'First = 0 and then Row /= None and then Big (Row) < Types'Length);

   function Code_Of (Types : Type_Array; Row : U32) return U8 is (Types (Big (Row)).Code)
   with Pre => Types'First = 0 and then Valid (Types, Row);

   function Is_Array (Types : Type_Array; Row : U32) return Boolean with
     Post => (if Is_Array'Result then Valid (Types, Row));

   function Dims (Types : Type_Array; Row : U32) return U32 is (Types (Big (Row)).Words_Count)
   with Pre => Types'First = 0 and then Valid (Types, Row);

   function Element (Types : Type_Array; Pools : Pool_Array; Row : U32) return U32 with
     Pre => Types'First = 0 and then Pools'First = 0;

   function Indexed (Pools : Pool_Array; Row : U32; Index_Of : U32) return U32;

   function Through (Types : Type_Array; Start : U32) return U32 with
     Pre => Types'First = 0,
     Post => Through'Result = None or else Valid (Types, Through'Result);

   function Says (Types : Type_Array; Start : U32) return Boolean;

   function Cluster_Base (Types : Type_Array; Start : U32) return U32 with
     Pre => Types'First = 0,
     Post => Cluster_Base'Result = None or else Valid (Types, Cluster_Base'Result);

   function Label (Pool : Byte_Array; Types : Type_Array; Start : U32) return Span with
     Pre => Types'First = 0,
     Post => Fits (Pool'Length, Big (Label'Result.First), Big (Label'Result.Len));

   function Same_Texts (Pool : Byte_Array; Types : Type_Array; Texts : Text_Array; A : U32; B : U32) return Boolean with
     Pre => Pool'First = 0 and then Types'First = 0 and then Texts'First = 0;

   function Members_Agree
     (Pool : Byte_Array; Types : Type_Array; Pools : Pool_Array; Words : Word_Array; A : U32; B : U32; Labels : Boolean)
      return Boolean with
     Pre => Pool'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0;

   function Same_Descriptor
     (Pool : Byte_Array; Types : Type_Array; Pools : Pool_Array; Words : Word_Array; A : U32; B : U32) return Boolean with
     Pre => Pool'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0;

   function Error_Cluster (Types : Type_Array; Pools : Pool_Array; Words : Word_Array; Row : U32) return Boolean with
     Pre => Types'First = 0 and then Pools'First = 0 and then Words'First = 0;

   function Is_Refnum (Types : Type_Array; Row : U32) return Boolean;

   function Names_Class (Types : Type_Array; Row : U32) return Boolean;

   No_Dims : constant U32 := None;

   function Refnum_Dims (Types : Type_Array; Pools : Pool_Array; Row : U32) return U32 with
     Pre => Types'First = 0 and then Pools'First = 0;

end Lw.Type_Reading;
