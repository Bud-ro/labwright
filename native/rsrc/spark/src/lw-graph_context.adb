with Lw.Derived_Tags;
with Lw.Declared_Tags;
with Lw.Heap_Ids;      use Lw.Heap_Ids;
with Lw.Graph_Facts;   use Lw.Graph_Facts;

package body Lw.Graph_Context is

   function Heap_Tag (K : Heap_Kind) return U32 is
     (if K = Diagram then Lw.Derived_Tags.Bdhb else Lw.Derived_Tags.Fphb);

   function Predates (Sections : Section_Array; Versions : Version_Row_Array) return Boolean is
      use Lw.Declared_Tags;
   begin
      for S of Sections loop
         if S.Tag = Vers then
            if S.Body_Table /= Code (T_Version) or else Big (S.Head) >= Versions'Length then
               return False;
            end if;
            return (Versions (Big (S.Head)).Version and Version_Mask) < Version_8_6;
         end if;
      end loop;
      return False;
   end Predates;

   procedure Count_Refs (References : Reference_Row_Array; Facts : in out Facts_Array) with
     Pre => References'First = 0 and then Facts'First = 0
   is
   begin
      for Ref of References loop
         if Ref.Owner /= None and then Big (Ref.Owner) < Facts'Length
           and then Facts (Big (Ref.Owner)).Ref_End < U32'Last
         then
            Facts (Big (Ref.Owner)).Ref_End := Facts (Big (Ref.Owner)).Ref_End + 1;
         end if;
      end loop;
   end Count_Refs;

   procedure Start_Refs (Facts : in out Facts_Array; Room : Length; Ok : in out Boolean) with
     Pre => Facts'First = 0
   is
      Running : Length := 0;
      N       : Length;
   begin
      for R in Facts'Range loop
         N := Big (Facts (R).Ref_End);
         if N > Room - Running then
            Ok := False;
            return;
         end if;
         Facts (R).Ref_First := U32 (Running);
         Facts (R).Ref_End := U32 (Running);
         Running := Running + N;
      end loop;
   end Start_Refs;

   procedure Fill_Refs
     (References : Reference_Row_Array; Facts : in out Facts_Array; Ref_Rows : in out U32_Array; Ok : in out Boolean)
   with
     Pre => Ref_Rows'First = 0 and then References'First = 0 and then Facts'First = 0
       and then Ref_Rows'Length = References'Length
   is
      O : U32;
      P : U32;
   begin
      for K in References'Range loop
         O := References (K).Owner;
         if O /= None and then Big (O) < Facts'Length then
            P := Facts (Big (O)).Ref_End;
            if Big (P) >= Ref_Rows'Length then
               Ok := False;
               return;
            end if;
            Ref_Rows (Big (P)) := U32 (K);
            Facts (Big (O)).Ref_End := P + 1;
         end if;
      end loop;
   end Fill_Refs;

   procedure Scan_Kind
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Pool     : Byte_Array;
      Objects  : Object_Row_Array;
      Facts    : in out Facts_Array;
      Scopes   : in out Graph_Scope_Array;
      S        : in out Scan_State)
   with
     Pre  => Heaps'First = 0 and then Records'First = 0 and then Pool'First = 0 and then Objects'First = 0
       and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Scopes'First = 0 and then S.Depth <= Scopes'Length,
     Post => S.Depth <= Scopes'Length
   is
      First : Length;
      Rows  : Big;
   begin
      for Sec of Sections loop
         pragma Loop_Invariant (S.Depth <= Scopes'Length);
         if Sec.Tag = Heap_Tag (S.Kind) and then Sec.Body_Table = Code (T_Heap) and then Big (Sec.Head) < Heaps'Length
         then
            First := S.Next;
            Scan_Heap (Records, Pool, Heaps (Big (Sec.Head)).Records_First, Heaps (Big (Sec.Head)).Records_Count,
                       Objects, Facts, Scopes, S);
            Rows := Big'Min (S.Next, Facts'Length);
            for R in First .. Rows - 1 loop
               Facts (R).Range_Of := S.Ranges;
            end loop;
            if S.Ranges < U32'Last then
               S.Ranges := S.Ranges + 1;
            end if;
         end if;
      end loop;
   end Scan_Kind;

   procedure Build
     (Sections   : Section_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      References : Reference_Row_Array;
      Facts      : out Facts_Array;
      Ref_Rows   : in out U32_Array;
      Scopes     : in out Graph_Scope_Array;
      Key        : in out U64_Array;
      Order      : in out U32_Array;
      Ok         : out Boolean)
   is
      S : Scan_State := (Next => 0, Depth => 0, Capture => None, Indexed => None, Kind => Diagram, Ranges => 0,
                            Failed => False);
   begin
      Facts := [others => Blank_Facts];
      Ok := True;
      Count_Refs (References, Facts);
      Start_Refs (Facts, Ref_Rows'Length, Ok);
      if not Ok then
         return;
      end if;
      Fill_Refs (References, Facts, Ref_Rows, Ok);
      if not Ok then
         return;
      end if;
      Lw.Oid_Index.Build (Objects, Objects'Length, Key, Order);
      Scan_Kind (Sections, Heaps, Records, Pool, Objects, Facts, Scopes, S);
      S.Kind := Panel;
      Scan_Kind (Sections, Heaps, Records, Pool, Objects, Facts, Scopes, S);
      Ok := not S.Failed;
   end Build;

end Lw.Graph_Context;
