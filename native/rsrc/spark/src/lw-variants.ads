with Lw.Rows;      use Lw.Rows;
with Lw.Store;     use Lw.Store;
with Lw.Types;     use Lw.Types;
with Lw.Flattened; use Lw.Flattened;
with Lw.Build;     use Lw.Build;
with Lw.Declared_Decode; use Lw.Declared_Decode;

package Lw.Variants with
  Always_Terminates
is

   procedure Decode
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Section    : U32;
      Start      : Big;
      Whole      : Boolean;
      Icon       : Boolean;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Finish     : out Big;
      Framed     : out Boolean)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length and then Pool_Count <= Pools'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Pool_Count <= Pools'Length and then Finish in Start .. Data'Length and then Row in 0 .. U32_Last
       and then (if W.State = Ok then Ready (W));

   procedure Decode_Section
     (Data       : Byte_Array;
      Pool       : Byte_Array;
      Base       : Length;
      Section    : U32;
      Version    : U32;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      Counts     : in out Tables;
      Steps      : in out Step_Count;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Result     : out Outcome)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Data'Length <= U32_Last - Base
       and then Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Pool_Count <= Pools'Length,
     Post => Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Pool_Count <= Pools'Length and then Row in 0 .. U32_Last;

end Lw.Variants;
