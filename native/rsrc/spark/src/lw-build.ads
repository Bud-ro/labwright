with Lw.Rows;  use Lw.Rows;
with Lw.Rules; use Lw.Rules;
with Lw.Octets;

package Lw.Build with
  Pure,
  Always_Terminates
is

   type Status is (Ok, Not_Rsrc, Too_Large, No_Room);

   for Status use (Ok => 0, Not_Rsrc => 1, Too_Large => 2, No_Room => 3);

   procedure Add_Bytes
     (Pool     : in out Byte_Array;
      Pool_Len : in out Length;
      Source   : Byte_Array;
      From     : Big;
      Count    : Big;
      Result   : out Span;
      State    : in out Status)
   with
     Pre  => Pool'First = 0 and then Source'First = 0 and then Pool_Len <= Pool'Length
       and then Fits (Source'Length, From, Count),
     Post => Pool_Len <= Pool'Length
       and then (if State = Ok then
                   Big (Result.First) = Pool_Len'Old and then Big (Result.Len) = Count
                   and then Pool_Len = Pool_Len'Old + Count
                   and then Lw.Octets.Same (Source, From, Pool, Pool_Len'Old, Count))
       and then (if State'Old /= Ok then State = State'Old and then Pool_Len = Pool_Len'Old)
       and then Pool_Len >= Pool_Len'Old
       and then (for all X in 0 .. Pool_Len'Old - 1 => Pool (X) = Pool'Old (X));

   procedure Deviate
     (Deviations      : in out Deviation_Array;
      Deviation_Count : in out Length;
      Pool            : in out Byte_Array;
      Pool_Len        : in out Length;
      Broken          : Deviation_Rule;
      Row             : U32;
      Source          : Byte_Array;
      From            : Big;
      Count           : Big;
      State           : in out Status)
   with
     Pre  => Deviations'First = 0 and then Pool'First = 0 and then Source'First = 0 and then Pool_Len <= Pool'Length
       and then Deviation_Count <= Deviations'Length
       and then Fits (Source'Length, From, Count),
     Post => Pool_Len <= Pool'Length and then Deviation_Count <= Deviations'Length
       and then Deviation_Count >= Deviation_Count'Old and then Pool_Len >= Pool_Len'Old
       and then (for all X in 0 .. Pool_Len'Old - 1 => Pool (X) = Pool'Old (X))
       and then (for all X in 0 .. Deviation_Count'Old - 1 => Deviations (X) = Deviations'Old (X))
       and then (if State = Ok then
                   Deviation_Count = Deviation_Count'Old + 1
                   and then Deviations (Deviation_Count'Old).Rule = Code (Broken)
                   and then Deviations (Deviation_Count'Old).Table = Code (Target (Broken))
                   and then Deviations (Deviation_Count'Old).Row = Row
                   and then Big (Deviations (Deviation_Count'Old).Content.Len) = Count
                   and then Big (Deviations (Deviation_Count'Old).Content.First) + Count <= Pool_Len
                   and then Lw.Octets.Same
                              (Source, From, Pool, Big (Deviations (Deviation_Count'Old).Content.First), Count)
                 else Deviation_Count = Deviation_Count'Old);

end Lw.Build;
