"""Cases for the command guard. They are only read by the guard, never run.

usage: python3 tests/guard_cases.py
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(ROOT, "plugin", "hooks"))
import guard  # noqa: E402

# A made-up project and home, so results do not depend on this computer.
PROJECT = "/home/someone/projects/app"
os.environ["HOME"] = "/home/someone"
for name in ("S", "X", "DIR", "TARGET"):
    os.environ.pop(name, None)

REFUSE = r"""
pkill -f node
pkill --full node
ls; pkill -9f node
pkill -u me -f x
sudo pkill -f node
mkfs.ext4 /dev/sda1
sudo mkfs -t ext4 /dev/nvme0n1p1
dd if=image.iso of=/dev/sda bs=4M
cat image.iso > /dev/sdb
:(){ :|:& };:
bash -c 'pkill -f node'
"""

ASK = r"""
rm -rf ~
rm -rf /
rm -rf .
rm -rf *
rm -rf ./*
rm -rf ../other
rm -fr ../other
rm -r -f ../other
rm --recursive ../other
rm -rf ~/projects/other
rm -rf "$HOME/projects/other"
rm -rf .git
rm -rf ./.git/objects
rm -rf dist/../..
rm -rf "$TARGET"
rm -rf "$TARGET/build"
rm -rf ./$X
rm -rf /tmp/*
rm -rf dist ../other
/bin/rm -rf ../other
\rm -rf ../other
sudo rm -rf /var/lib/postgresql
cd .. && rm -rf other
cd "$DIR" && rm -rf build
echo "$(rm -rf ../other)"
echo `rm -rf ../other`
for d in dist ../other; do rm -rf "$d"; done
if true; then rm -rf ../other; fi
ls | xargs rm -rf
bash -c 'rm -rf ../other'
echo 'rm -rf ../other' | bash
eval "rm -rf ../other"
ssh server 'rm -rf app'
docker exec web rm -rf /var/www
find .. -name '*.log' -delete
find . -delete
find /home/someone -name x -exec rm -rf {} +
git push --force
git push --force origin main
git push origin main --force
git push -f
git push -uf origin main
git push origin +main
git push --mirror backup
git -C ../app push -f
git -c push.default=current push --force
git reset --hard
git reset --hard HEAD~3
git fetch && git reset --hard origin/main
git clean -fd
git clean -xdf
git checkout .
git checkout -- .
git checkout -f main
git switch --discard-changes main
git restore .
git restore --staged --worktree .
git stash drop
git stash clear
psql -c 'DROP DATABASE shop'
psql shop -c "drop table if exists users"
psql -c 'drop   schema public cascade'
PGPASSWORD=x psql -c 'TRUNCATE users'
mysql -e 'TRUNCATE TABLE users'
sqlite3 app.db 'DELETE FROM users'
sqlite3 app.db 'DELETE FROM users; SELECT * FROM a WHERE b=1'
echo 'DROP TABLE users;' | psql shop
docker exec -i db psql -U app -c 'DROP DATABASE shop'
docker compose exec -T db psql -c 'DROP DATABASE shop'
kubectl exec db-0 -- psql -c 'DROP DATABASE shop'
mongosh shop --eval 'db.dropDatabase()'
dropdb shop
mysqladmin drop shop
npx prisma migrate reset
npx prisma migrate reset --force
pnpm prisma db push --force-reset
pnpm exec prisma db push --accept-data-loss
npx drizzle-kit push --force
supabase db reset
bin/rails db:drop
bundle exec rake db:reset
python manage.py flush
./manage.py flush --no-input
php artisan migrate:fresh --seed
docker volume rm app_data
docker volume prune -f
docker system prune -af --volumes
docker compose down -v
docker compose -f dev.yml down --volumes
docker-compose down -v
terraform destroy
terraform -chdir=infra destroy -auto-approve
terraform apply -destroy
tofu destroy
pulumi destroy --yes
npx cdk destroy
gh repo delete someone/app --yes
kubectl delete namespace shop
kubectl -n x delete ns shop
aws s3 rb s3://bucket --force
aws s3 rm s3://bucket/data --recursive
timeout 60 terraform destroy
env A=1 terraform destroy
"""

ALLOW = r"""
pkill node
kill 123
pkill node; rm -f x
ls -f
rm -rf dist
rm -rf ./dist node_modules
rm -rf dist/*
rm -rf packages/*/dist
rm -f notes.txt
rm ../other/file.txt
rm -rf /tmp/work
rm -rf -- dist
S=/tmp/work; rm -rf $S/a $S/b
S=/tmp/work; rm -rf "$S/$X"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; rm -rf "$T"
rm -rf "$(mktemp -d)"
cd /tmp/work && rm -rf build
cd packages/web && rm -rf dist
(cd /tmp/work && make); rm -rf dist
for d in dist build; do rm -rf "$d"; done
rm -rf /home/someone/projects/app/dist
find . -name '*.pyc' -delete
find dist -type f -delete
find . -name '*.md' -exec grep -l rm {} +
git push
git push -u origin feature
git push --force-with-lease
git push --force --dry-run
git reset HEAD~1
git reset --soft HEAD~1
git clean -n
git clean -nfd
git checkout -b feature
git checkout main
git checkout -- src/app.ts
git restore src/app.ts
git restore --staged .
git branch -D old
git stash
git stash pop
git -C /tmp/work reset --hard
cd /tmp/work && git reset --hard && git clean -fd
git commit -m "drop database shop; rm -rf ~ and git push --force"
git commit -m 'Stop using pkill -f'
git log --grep='reset --hard'
grep -rn "rm -rf" scripts
grep -rn 'DROP TABLE' migrations | head
rg "pkill -f"
echo "git push --force"
# rm -rf ~
psql -c 'SELECT 1'
psql -c "DELETE FROM users WHERE id = 1"
psql -c "SELECT truncated FROM logs"
sqlite3 app.db 'DROP INDEX a'
npx prisma migrate dev
npx prisma db push
npx drizzle-kit push
bin/rails db:migrate
python manage.py migrate
python3 script.py
docker compose down
docker compose run -v ./a:/a web
docker image prune -f
docker system prune
docker run --rm -v "$PWD:/w" alpine sh -c 'rm -rf /w/x'
terraform plan
terraform plan -destroy
terraform destroy --help
gh repo view
gh pr create --body "terraform destroy is now refused"
kubectl delete pod web
aws s3 ls
aws s3 rm s3://bucket/one.txt
dd if=/dev/zero of=disk.img count=1
echo done > /dev/null 2>&1
command -v rm
case $1 in a) ls ;; *) echo no ;; esac
echo $((1 + 2)) ${X:-none} "${X%.md}"
"""

# Cases with more than one line: (wanted, command)
LONG = [
    ("allow", "cat > migrations/2.sql <<'E'\nDROP TABLE users;\nE\nls"),
    ("allow", "cat <<E > notes.md\nrm -rf ~ isn't \"safe\nE\ngit status"),
    ("allow", "git commit -F - <<'E'\nAsk before git reset --hard\nE"),
    ("allow", "git commit -m \"$(cat <<'E'\nDon't use git reset --hard :)\nE\n)\" && git push"),
    ("ask", "echo \"$(cat <<'E'\nisn't\nE\n)\"; rm -rf ../other"),
    ("allow", "python3 - <<'E'\nprint('rm -rf ~')\nE"),
    ("allow", "rm -rf \\\n  dist"),
    ("ask", "psql shop <<'E'\nDROP TABLE users;\nE"),
    ("ask", "cat <<E | psql shop\nDROP TABLE users;\nE"),
    ("ask", "psql <<< 'DROP DATABASE shop'"),
    ("ask", "bash <<'E'\nrm -rf ../other\nE"),
    ("ask", "cat <<'E' > x\ntext\nE\nrm -rf ../other"),
    ("ask", "psql shop <<'E'\nDELETE FROM users -- where?\n;\nE"),
    ("allow", "psql shop <<'E'\n-- DROP TABLE users\nSELECT 1;\nE"),
    # Text that is not valid shell: asked about only when it looks destructive.
    ("ask", "rm -rf ../other 'unclosed"),
    ("allow", "echo 'unclosed"),
]

cases = [(want, line) for want, text in (("refuse", REFUSE), ("ask", ASK), ("allow", ALLOW))
         for line in text.strip().splitlines()] + LONG
failed = 0
for want, command in cases:
    got, reason = guard.judge(command, PROJECT)
    if got != want:
        failed += 1
        print(f"wanted {want}, got {got} ({reason}): {command}")

# Started in the home folder, nothing in it counts as "the project".
if guard.judge("rm -rf projects", "/home/someone")[0] != "ask":
    failed += 1
    print("the home folder was treated as a project")

print(f"{len(cases) + 1 - failed} of {len(cases) + 1} guard cases passed")
sys.exit(1 if failed else 0)
