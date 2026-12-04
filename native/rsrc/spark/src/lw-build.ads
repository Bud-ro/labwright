with Lw.Rows;  use Lw.Rows;
with Lw.Rules; use Lw.Rules;

package Lw.Build with
  Pure,
  Always_Terminates
is

   type Status is (Ok, Not_Rsrc, Too_Large, No_Room);

   for Status use (Ok => 0, Not_Rsrc => 1, Too_Large => 2, No_Room => 3);

   procedure Add_Bytes
     (Pool     : in out Bytes;
      Pool_Len : in out Length;
      Source   : Bytes;
      From     : Big;
      Count    : Big;
      Result   : out Span;
      State    : in out Status)
   with
     Pre  => Pool_Len <= Pool'Length and then Fits (Source'Length, From, Count),
     Post => Pool_Len <= Pool'Length
       and then (if State = Ok then Big (Result.First) + Big (Result.Len) = Pool_Len)
       and then (if State'Old /= Ok then State = State'Old and then Pool_Len = Pool_Len'Old);

   procedure Deviate
     (Deviations      : in out Deviation_Table;
      Deviation_Count : in out Length;
      Pool            : in out Bytes;
      Pool_Len        : in out Length;
      Broken          : Deviation_Rule;
      Row             : U32;
      Source          : Bytes;
      From            : Big;
      Count           : Big;
      State           : in out Status)
   with
     Pre  => Pool_Len <= Pool'Length and then Deviation_Count <= Deviations'Length
       and then Fits (Source'Length, From, Count),
     Post => Pool_Len <= Pool'Length and then Deviation_Count <= Deviations'Length
       and then Deviation_Count >= Deviation_Count'Old;

end Lw.Build;
