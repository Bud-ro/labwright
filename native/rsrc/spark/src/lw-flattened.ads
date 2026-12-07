with Lw.Rows;  use Lw.Rows;
with Lw.Build; use Lw.Build;
with Lw.Types; use Lw.Types;

package Lw.Flattened with
  Pure,
  Always_Terminates
is

   Max_Depth : constant := 64;
   Max_Steps : constant := 2 ** 24;

   subtype Level is Big range 0 .. Max_Depth + 1;
   subtype Step_Count is Big range 0 .. Max_Steps;
   subtype Major_Number is Big range 0 .. 165;
   subtype Minor_Number is Big range 0 .. 15;

   type Version is record
      Major : Major_Number;
      Minor : Minor_Number;
   end record;

   Variant_First   : constant Version := (Major => 8, Minor => 0);
   Pooled_Variant  : constant Version := (Major => 8, Minor => 6);
   Operation_Later : constant Version := (Major => 10, Minor => 0);

   function Version_Of (Word : U32) return Version;

   function At_Least (V : Version; Than : Version) return Boolean is
     (V.Major > Than.Major or else (V.Major = Than.Major and then V.Minor >= Than.Minor));

   type Scope is record
      First : Length;
      Count : Length;
   end record;

   No_Scope : constant Scope := (First => 0, Count => 0);

   type Context is record
      Base      : Length;
      Saved     : Version;
      Pooled    : Scope;
      Top_Known : Boolean;
      Top_First : Length;
      Top_Count : Length;
      Flattened : Boolean;
   end record;

   type Fault_State is record
      Failed : Boolean;
      At_Pos : Length;
   end record;

   type Walk is record
      Steps  : Step_Count;
      F      : Fault_State;
      Counts : Tables;
      State  : Status;
   end record;

   function Fits_Tables
     (Counts : Tables; Types : Type_Array; Words : Word_Array; Texts : Text_Array; Deviations : Deviation_Array;
      Pend_Row : U32_Array; Pend_At : U32_Array; Pend_End : U32_Array) return Boolean
   is
     (Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Deviations'First = 0
       and then Pend_Row'First = 0 and then Pend_At'First = 0 and then Pend_End'First = 0
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
      and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
      and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
      and then Pend_End'Length = Pend_Row'Length);

   function Sound
     (C : Context; W : Walk; Data : Byte_Array; Types : Type_Array; Words : Word_Array; Texts : Text_Array;
      Deviations : Deviation_Array; Pend_Row : U32_Array; Pend_At : U32_Array; Pend_End : U32_Array) return Boolean
   is
     (Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Data'Length <= U32_Last - C.Base and then W.F.At_Pos <= Data'Length
      and then Fits_Tables (W.Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End));

   function Ready (W : Walk) return Boolean is (not W.F.Failed and then W.State = Ok);

   procedure Fail (F : out Fault_State; Len : Length; At_Offset : Big) with
     Pre  => At_Offset >= 0,
     Post => F.Failed and then F.At_Pos <= Len;

   procedure Member (S : Scope; Index : U32; Len : Length; At_Offset : Big; F : in out Fault_State; Row : out Big)
   with
     Pre  => At_Offset >= 0 and then F.At_Pos <= Len,
     Post => F.At_Pos <= Len and then Row in 0 .. U32_Last and then (if F'Old.Failed then F.Failed);

   procedure Packed_Word (Data : Byte_Array; At_Offset : Big; Value : out U32; After : out Big; Found : out Boolean) with
     Pre  => Data'First = 0 and then At_Offset in 0 .. Data'Length,
     Post => After in At_Offset .. Data'Length;

   subtype Rank is Big range 0 .. 3;

   function Variant_Measure (L : Level; R : Rank) return Big is (4 * (Max_Depth + 1 - L) + R);

   procedure Value_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      Row        : Big;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   with
     Pre               => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length,
     Post              => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length,
     Subprogram_Variant => (Decreases => Variant_Measure (L, 2));

   procedure Variant_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   with
     Pre               => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length,
     Post              => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length,
     Subprogram_Variant => (Decreases => Variant_Measure (L, 3));

end Lw.Flattened;
