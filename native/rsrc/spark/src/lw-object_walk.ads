with Lw.Rows;        use Lw.Rows;
with Lw.Heap_Ids;    use Lw.Heap_Ids;
with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Object_Work; use Lw.Object_Work;

package Lw.Object_Walk with
  Pure,
  Always_Terminates
is

   type Capture is record
      Active   : Boolean;
      Owner    : U32;
      Depth    : Length;
      Run_Open : Boolean;
   end record;

   Idle : constant Capture := (Active => False, Owner => None, Depth => 0, Run_Open => False);

   type Walk_State is record
      Objects : Length;
      Refs    : Length;
      Depth   : Length;
      Kind    : Heap_Kind;
      Runs    : Capture;
      Failed  : Boolean;
   end record;

   function Fits
     (S : Walk_State; Objects : Object_Row_Array; Work : Work_Array; Refs : Reference_Row_Array; Scopes : Scope_Array)
      return Boolean
   is (Objects'First = 0 and then Work'First = 0 and then Refs'First = 0 and then Scopes'First = 0
       and then Work'Length = Objects'Length and then S.Objects <= Objects'Length and then S.Refs <= Refs'Length
       and then S.Depth <= Scopes'Length);

   procedure Walk_Heap
     (Records : Record_Array;
      Pool    : Byte_Array;
      First   : U32;
      Count   : U32;
      Objects : in out Object_Row_Array;
      Work    : in out Work_Array;
      Refs    : in out Reference_Row_Array;
      Scopes  : in out Scope_Array;
      S       : in out Walk_State)
   with
     Pre  => Records'First = 0 and then Pool'First = 0 and then Fits (S, Objects, Work, Refs, Scopes),
     Post => Fits (S, Objects, Work, Refs, Scopes) and then S.Objects >= S.Objects'Old;

end Lw.Object_Walk;
